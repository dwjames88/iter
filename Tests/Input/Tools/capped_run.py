#!/usr/bin/env python3
"""capped_run.py SECONDS [--grace N] [--also-match ABSOLUTE_PATH]... -- COMMAND [ARG...]

Runs COMMAND with a cap that is real. `timeout N cmd` sends TERM once; `xcrun simctl spawn` ignores TERM, so the cap never ended a run (seen 25 Dec: a run at
16 minutes under a 15-minute cap). This wrapper starts COMMAND in a session of its own (so everything it starts is in one process group), waits SECONDS, and past
that ends ONLY processes it can show are its own. There are three kinds, and each has its own rule, applied when the process is found AND again just before every signal
(`ps` is read afresh for that pid):

  GROUP   a process of the session this wrapper started (same process group). Signalled only while it is still in that group and it is shown to be this
          worktree's: its command line has the worktree's path or `simctl`, or its working directory is inside the worktree (`swift test` run from Packages/Iter has
          neither path nor simctl on its command line: on 25 Dec a capped `swift test` was reported ended and kept running because the rule asked for the text only).
  KIN     a descendant (child, grandchild, ...) of a process of that group that has left the group (`swiftpm-testing-helper` starts in a group of its own: on 25 Dec 12:06Z a
          capped `swift test` was ended and its helper kept running for nine minutes). SELECTED BY LINEAGE ONLY, never by name or text: the parent links (`ps -o ppid`) are
          read once when the cap passes, and a process is kin only if following them upward from it reaches a process of the group. It must also pass the GROUP's worktree
          test (its command line has the worktree's path or `simctl`, or its working directory is inside it), and at the moment of each signal `ps` must still show exactly
          the command line it had when it was found (a pid reused by something else is not it). A `swiftpm-testing-helper` that is not a descendant of this run, of this
          worktree (an earlier run's) or of another, is never selected.
  MATCH   a process outside that group that is the test agent `xcrun simctl spawn` started inside a simulator (it is not a child of anything of ours). It is found
          through --also-match PATH, which MUST be an absolute path (anything else is refused, exit 2: no short text, ever). Its command line must contain BOTH
          "/Agents/xctest" and exactly that path as a whole argument (the path preceded by the start of the line or a space and followed by the end of the line or a
          space, so `/x/Foo.xctest.decoy` and `/other/x/Foo.xctest` are not `/x/Foo.xctest`). The group's allowance ("or simctl in the command") does NOT apply to
          these: a process found by text is ended only if it still says exactly that, at the moment of the signal.

Never an ancestor of this process (the shell that started the wrapper may well spell a bundle path out on its own command line), never this process itself.
TERM to each; GRACE seconds (default 15); whatever is still there and still qualifies gets KILL.

Never a name or a pattern kill. Output (stderr): one line per decision, starting "capped_run:". Exit status: COMMAND's own; 124 when the cap ended it (as `timeout`
gives it), so a verdict that maps 124 to FAIL (scripts/test-ios-package.sh, scripts/test-input-ios.sh) never reads a capped run as a pass; 2 for a refused argument.

--selftest   no simulator: runs the wrapper on a fake runner that ignores TERM (a shell that traps it and a child that does too, detached like a process a simulator
             starts) with a 3 s cap and a 2 s grace, and checks that every one of them is gone and the status is 124; that decoys are left alone and still alive (an
             agent-shaped process with a DIFFERENT absolute bundle path, one with the right path but no /Agents/xctest, one whose path only EXTENDS the right one);
             that a relative or too-short --also-match is refused with status 2; that an ancestor whose own command line spells out both strings is never signalled;
             that a member of the run's own group is ended when its command line shows nothing of the worktree but its working directory is inside it (and left alone
             when it is elsewhere); and the pure rule (`strict_match`, `may_signal`) on a table of command lines. The last line is "capped_run selftest: PASS" or "FAIL: <rows>".
"""
import os, re, signal, subprocess, sys, time
from pathlib import Path

ROOT = str(Path(__file__).resolve().parents[3])


def say(msg):
    print(f"capped_run: {msg}", file=sys.stderr, flush=True)


def ps_table():
    """[(pid, pgid, command)], and ppid by pid in PPID."""
    out = subprocess.run(["ps", "-axo", "pid=,ppid=,pgid=,command="], capture_output=True, text=True).stdout
    rows = []
    PPID.clear()
    for line in out.splitlines():
        parts = line.strip().split(None, 3)
        if len(parts) == 4 and parts[0].isdigit() and parts[1].isdigit() and parts[2].isdigit():
            rows.append((int(parts[0]), int(parts[2]), parts[3]))
            PPID[int(parts[0])] = int(parts[1])
    return rows


PPID = {}


def ancestors():
    chain, p = set(), os.getpid()
    while p in PPID and p not in chain and p > 1:
        chain.add(p)
        p = PPID[p]
    chain.add(p)
    return chain


def command_of(pid):
    r = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True)
    return r.stdout.strip()


def mine(command):
    """The GROUP allowance, by text: this worktree's path or simctl in the command line."""
    return ROOT in command or "simctl" in command


def cwd_of(pid):
    """The working directory of a process (lsof, read only), or "" when it cannot be read."""
    r = subprocess.run(["lsof", "-a", "-p", str(pid), "-d", "cwd", "-Fn"], capture_output=True, text=True).stdout
    for line in r.splitlines():
        if line.startswith("n"):
            return line[1:]
    return ""


def in_root(path):
    return path == ROOT or path.startswith(ROOT + "/")


def strict_match(command, path):
    """The MATCH rule: the command line holds /Agents/xctest and `path` as a whole argument."""
    if "/Agents/xctest" not in command:
        return False
    return re.search(r"(?<!\S)" + re.escape(path) + r"(?!\S)", command) is not None


def check_also(path):
    """Returns an error text for an --also-match value that is not an absolute path (or is the root), else None."""
    if not path.startswith("/") or path.rstrip("/") == "" or "\n" in path:
        return f"--also-match needs an absolute path to a bundle, never short text (got {path!r})"
    return None


def ps_one(pid):
    """(pgid, command) of one pid read afresh, or None when it is gone."""
    r = subprocess.run(["ps", "-o", "pgid=,command=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    parts = r.split(None, 1)
    if len(parts) == 2 and parts[0].isdigit():
        return int(parts[0]), parts[1]
    return None


def may_signal(kind, pgid, command, group, also, pid=None, cwd=None, recorded=None):
    """The rule applied to what `ps` says NOW. kind is "group", "kin" or "match". `cwd` is a given working directory (the self-test's) or read for `pid` when the text does not decide.
    `recorded` (kin only) is the command line the process had when it was found: a different one now means the pid is someone else's."""
    if kind in ("group", "kin"):
        if kind == "group" and pgid != group:
            return False
        if kind == "kin" and recorded is not None and command != recorded:
            return False
        if mine(command):
            return True
        if cwd is None and pid is not None:
            cwd = cwd_of(pid)
        return in_root(cwd or "")
    return any(strict_match(command, p) for p in also)


def collect(group, also):
    """{pid: (kind, command)}; a member of the group is "group" even when its command line also matches; a descendant of a member that is no longer in the group is "kin"."""
    found = {}
    rows = ps_table()
    skip = ancestors()   # this process and every process above it (the shell that spelled a bundle path out on its command line)
    members = {pid for pid, pgid, _ in rows if pgid == group and pid not in skip}
    children = {}
    for child, parent in PPID.items():
        children.setdefault(parent, []).append(child)
    kin, stack = set(), list(members)
    while stack:
        for c in children.get(stack.pop(), []):
            if c not in kin and c not in members and c not in skip:
                kin.add(c)
                stack.append(c)
    for pid, pgid, command in rows:
        if pid in skip:
            continue
        if pgid == group:
            found[pid] = ("group", command)
        elif pid in kin:
            found[pid] = ("kin", command)
        elif any(strict_match(command, p) for p in also):
            found[pid] = ("match", command)
    return found


def end(group, also, grace):
    targets = collect(group, also)
    if not targets:
        say("nothing of the run is left")
        return
    live, recorded = {}, {}
    for pid, (kind, command) in sorted(targets.items()):
        if may_signal(kind, group, command, group, also, pid=pid, recorded=command):   # found as a group member: its pgid is the group's by construction
            live[pid] = kind
            recorded[pid] = command
        else:
            say(f"left alone (the {kind} rule is not met: no worktree path or simctl in its command line and its working directory is not inside the worktree, or no longer the command found): pid {pid}: {command[:120]}")
    def alive_and_ours(pid):
        now = ps_one(pid)
        return now is not None and may_signal(live[pid], now[0], now[1], group, also, pid=pid, recorded=recorded[pid]), now
    for pid, kind in live.items():
        ok, now = alive_and_ours(pid)
        if ok:
            say(f"TERM pid {pid} ({kind}): {now[1][:140]}")
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        elif now is not None:
            say(f"left alone at the signal (the {kind} rule no longer holds): pid {pid}: {now[1][:120]}")
    deadline = time.time() + grace
    while time.time() < deadline and any(ps_one(p) is not None and alive_and_ours(p)[0] for p in live):
        time.sleep(0.5)
    for pid, kind in live.items():
        ok, now = alive_and_ours(pid)
        if ok:
            say(f"KILL pid {pid} ({kind}; still there {grace} s after TERM): {now[1][:140]}")
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
    time.sleep(0.5)


def run(cap, grace, also, cmd):
    proc = subprocess.Popen(cmd, start_new_session=True)
    group = proc.pid
    try:
        rc = proc.wait(timeout=cap)
        return rc
    except subprocess.TimeoutExpired:
        say(f"the cap of {cap} s passed; ending the run's own processes (group {group}, TERM, {grace} s, KILL)")
        end(group, also, grace)
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        say(f"ended after {cap} s: status 124")
        return 124


def selftest():
    import tempfile
    rows, failed = [], []

    def row(name, ok, detail=""):
        rows.append(f"  {'ok  ' if ok else 'FAIL'} {name}{(': ' + detail) if detail else ''}")
        if not ok:
            failed.append(name)

    d = Path(tempfile.mkdtemp(prefix="capped-selftest-", dir=Path(ROOT) / "build"))
    (d / "Agents").mkdir()
    stubborn = d / "Agents" / "xctest"
    stubborn.write_text("#!/bin/bash\ntrap '' TERM\nwhile true; do sleep 1; done\n")
    # The two `swiftpm-testing-helper`s of the self-test: stubs (a shell loop), one started by the run itself (it leaves the run's group, as the real one does), one of "another worktree".
    helper_dir = d / "pm"
    helper_dir.mkdir()
    helper = helper_dir / "swiftpm-testing-helper"
    helper.write_text("#!/bin/bash\nwhile true; do sleep 1; done\n")
    helper.chmod(0o755)
    other_wt = Path(tempfile.mkdtemp(prefix="capped-otherwt-"))
    other_helper = other_wt / "swiftpm-testing-helper"
    other_helper.write_text("#!/bin/bash\nwhile true; do sleep 1; done\n")
    other_helper.chmod(0o755)
    runner = d / "runner.sh"
    # The runner ignores TERM, starts a child in its own group that ignores it too (a process a simulator would start), and prints a passing-looking summary.
    # Two more members of the run's own group, whose command lines name nothing of the worktree (`sleep 600`): one working in the worktree (it must be ended), one in /tmp (it must not).
    runner.write_text(f"#!/bin/bash\ntrap '' TERM\n( set -m; nohup /bin/bash {stubborn} {d}/fake.xctest >/dev/null 2>&1 & )\n"
                      f"( cd {ROOT} && exec sleep 600 ) >/dev/null 2>&1 &\necho $! > {d}/inroot.pid\n"
                      f"( cd /tmp && exec sleep 601 ) >/dev/null 2>&1 &\necho $! > {d}/intmp.pid\n"
                      f"( cd {ROOT} && /bin/bash -c 'set -m; sleep 602 & echo $! > {d}/kin.pid; wait' ) >/dev/null 2>&1 &\n"
                      f"( cd /tmp && /bin/bash -c 'set -m; sleep 604 & echo $! > {d}/kinelsewhere.pid; wait' ) >/dev/null 2>&1 &\n"
                      f"( cd {ROOT} && /bin/bash -c 'set -m; /bin/bash {helper} --test-bundle-path {ROOT}/Packages/Iter/.build/x & echo $! > {d}/helper.pid; wait' ) >/dev/null 2>&1 &\n"
                      f"echo 'Test run with 1 tests in 1 suites passed after 0.001 seconds'\nwhile true; do sleep 1; done\n")
    for f in (stubborn, runner):
        f.chmod(0o755)
    fake = f"{d}/fake.xctest"
    started = []

    def decoy(argv):
        pr = subprocess.Popen(argv, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        started.append(pr)
        return pr

    stranger = decoy(["sleep", "60"])
    # a helper of THIS worktree that the run did not start (an earlier run of mine): its own session, working directory and bundle path in the worktree: it passes the worktree test, so only the
    # lineage rule can leave it alone
    near = subprocess.Popen(["/bin/bash", str(helper), "--test-bundle-path", f"{ROOT}/Packages/Iter/.build/earlier-run"], cwd=ROOT, start_new_session=True,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    started.append(near)
    # another worktree's helper: its own session, working directory and bundle path elsewhere, not a descendant of the run
    other = subprocess.Popen(["/bin/bash", str(other_helper), "--test-bundle-path", f"{other_wt}/Packages/Iter/.build/x"], cwd=other_wt, start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    started.append(other)
    # Decoys, all outside the run's group, all with this worktree's path in their command line (the old rule's allowance would have covered every one of them):
    d_other = decoy(["/bin/bash", str(stubborn), f"{d}/OTHER.xctest"])                 # agent-shaped, a DIFFERENT absolute bundle path
    d_nopath = decoy(["/bin/bash", "-c", "while true; do sleep 1; done", fake])        # the right path, no /Agents/xctest
    d_extend = decoy(["/bin/bash", str(stubborn), f"{fake}.decoy"])                    # /Agents/xctest and a path that only EXTENDS the right one
    d_inside = decoy(["/bin/bash", str(stubborn), f"/elsewhere{fake}"])                # the right path as the END of a longer path
    time.sleep(0.5)

    # ---- the run itself, with an ancestor whose own command line spells out both strings (the case that bit on 25 Dec) ----
    marker = d / "ancestor-survived"
    me = Path(__file__).resolve()
    inner = f": {stubborn} {fake} ; {sys.executable} -I {me} 3 --grace 2 --also-match {fake} -- /bin/bash {runner} ; echo done > {marker}"
    t0 = time.time()
    r = subprocess.run(["/bin/bash", "-c", inner], capture_output=True, text=True)
    took = time.time() - t0
    time.sleep(1)
    left = [p for p, _, c in ps_table() if str(runner) in c or strict_match(c, fake)]
    row("the overstaying run ended (the wrapper's own status 124 is not visible through the shell; its summary line is)", "ended after 3 s: status 124" in r.stderr, r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "no output")
    row("nothing of the fake run is left (the TERM-ignoring runner and its detached agent are gone)", not left, str(left or "none"))
    row("took about cap + grace, not longer", took < 3 + 2 + 8, f"{took:.1f} s")
    row("the ancestor whose command line spells /Agents/xctest and the path was never signalled (it wrote its marker)", marker.exists())
    row("an unrelated process was left alone", stranger.poll() is None)

    def alive(pidfile):
        try:
            pid = int((d / pidfile).read_text().strip())
        except Exception:
            return None, None
        r = subprocess.run(["ps", "-o", "command=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
        return pid, bool(r)
    pid_in, in_alive = alive("inroot.pid")
    pid_tmp, tmp_alive = alive("intmp.pid")
    row("a member of the run's group with no worktree text on its command line but its working directory in the worktree (`swift test` from Packages/Iter) was ended", pid_in is not None and in_alive is False, f"pid {pid_in}")
    row("a member of the run's group with no worktree text and its working directory elsewhere was left alone", pid_tmp is not None and tmp_alive is True, f"pid {pid_tmp}")
    if pid_tmp and tmp_alive:   # the test's own process, started above: end it now (its cwd is /tmp and it is `sleep 601`)
        if subprocess.run(["ps", "-o", "command=", "-p", str(pid_tmp)], capture_output=True, text=True).stdout.strip() == "sleep 601":
            os.kill(pid_tmp, signal.SIGKILL)
    pid_kin, kin_alive = alive("kin.pid")
    pid_kin2, kin2_alive = alive("kinelsewhere.pid")
    row("a descendant of the run that moved to a group of its own (`sleep 602`, working directory in the worktree, nothing of it on its command line: `swiftpm-testing-helper`) was ended", pid_kin is not None and kin_alive is False, f"pid {pid_kin}")
    row("a descendant that moved to a group of its own with its working directory elsewhere was left alone", pid_kin2 is not None and kin2_alive is True, f"pid {pid_kin2}")
    if pid_kin2 and kin2_alive:
        if subprocess.run(["ps", "-o", "command=", "-p", str(pid_kin2)], capture_output=True, text=True).stdout.strip() == "sleep 604":
            os.kill(pid_kin2, signal.SIGKILL)
    pid_helper, helper_alive = alive("helper.pid")
    row("a `swiftpm-testing-helper` descended from the run (its own group, the worktree's bundle path on its command line) was ended", pid_helper is not None and helper_alive is False, f"pid {pid_helper}")
    row("an unrelated `swiftpm-testing-helper` of another worktree (its own session, nothing of ours) was left alone and is still alive", other.poll() is None)
    row("a `swiftpm-testing-helper` of THIS worktree that is not a descendant of the run (an earlier run's; cwd and bundle path in the worktree) was left alone and is still alive", near.poll() is None)
    row("a decoy with /Agents/xctest and a DIFFERENT absolute bundle path was left alone and is still alive", d_other.poll() is None)
    row("a decoy with the right path and no /Agents/xctest was left alone and is still alive", d_nopath.poll() is None)
    row("a decoy whose path only extends the right one (.decoy) was left alone and is still alive", d_extend.poll() is None)
    row("a decoy with the right path as the end of a longer path was left alone and is still alive", d_inside.poll() is None)
    row("no TERM or KILL line of the run names a decoy",
        not any(("TERM" in l or "KILL" in l) and any(x in l for x in ("OTHER.xctest", ".decoy", "/elsewhere", "while true")) for l in r.stderr.splitlines()))

    # ---- refusals ----
    for bad in ("Fake.xctest", "xctest", "/", "relative/Fake.xctest", "."):
        pr = subprocess.run([sys.executable, "-I", str(me), "1", "--also-match", bad, "--", "/usr/bin/true"], capture_output=True, text=True)
        row(f"--also-match {bad!r} is refused with status 2 and a message about an absolute path", pr.returncode == 2 and "absolute" in pr.stderr, f"status {pr.returncode}")
    pr = subprocess.run([sys.executable, "-I", str(me), "1", "--also-match", f"{d}/Fine.xctest", "--", "/usr/bin/true"], capture_output=True, text=True)
    row("an absolute path is accepted (a command that ends at once runs and returns its own status 0)", pr.returncode == 0, f"status {pr.returncode}")

    # ---- the pure rule ----
    P = "/w/build/Products/Debug-iphonesimulator/Foo.xctest"
    X = "/Applications/Xcode.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/Library/Xcode/Agents/xctest"
    table = [
        ("the real agent line", f"{X} -XCTest Foo {P}", True),
        ("the agent line, path last, no filter", f"{X} {P}", True),
        ("a different bundle", f"{X} -XCTest Foo /w/build/Products/Debug-iphonesimulator/Bar.xctest", False),
        ("the path without the agent", f"/bin/sh -c sleep {P}", False),
        ("the agent without the path", f"{X} -XCTest Foo", False),
        ("a path that extends", f"{X} {P}.x", False),
        ("the path as the end of a longer one", f"{X} /prefix{P}", False),
        ("the path inside a quoted shell string", f"/bin/bash -c ': {X} {P}; sleep 1'", False),   # `{P};` is not a whole argument
    ]
    for name, cmd, want in table:
        row(f"strict_match: {name} -> {want}", strict_match(cmd, P) is want)
    row("may_signal: a MATCH process with simctl in its command line but not the strict text is NOT signalled (the group's allowance does not apply)",
        may_signal("match", 4242, f"/usr/bin/simctl spawn UDID {ROOT}/something", 9999, [P]) is False)
    row("may_signal: a GROUP process that has left the group (pid reuse) is NOT signalled",
        may_signal("group", 4242, f"/usr/bin/simctl spawn UDID {ROOT}/x", 9999, []) is False)
    row("may_signal: a GROUP process in the group with this worktree in its command line is signalled",
        may_signal("group", 9999, f"/bin/bash {ROOT}/build/x.sh", 9999, []) is True)
    row("may_signal: a GROUP process with no worktree text but its working directory in the worktree is signalled",
        may_signal("group", 9999, "swift-test -j 2 --filter X", 9999, [], cwd=f"{ROOT}/Packages/Iter") is True)
    row("may_signal: a GROUP process with no worktree text and its working directory elsewhere (or a sibling folder that only starts with the same letters) is NOT signalled",
        may_signal("group", 9999, "sleep 600", 9999, [], cwd="/tmp") is False and may_signal("group", 9999, "sleep 600", 9999, [], cwd=ROOT + "-other/x") is False)
    row("may_signal: a GROUP process that left the group is NOT signalled even with its cwd in the worktree",
        may_signal("group", 1234, "swift-test", 9999, [], cwd=ROOT) is False)

    row("may_signal: a KIN process (left the group) with this worktree as its working directory is signalled",
        may_signal("kin", 1234, "swiftpm-testing-helper --test-bundle-path x", 9999, [], cwd=ROOT, recorded="swiftpm-testing-helper --test-bundle-path x") is True)
    row("may_signal: a KIN process whose command line is not the one found (the pid was reused) is NOT signalled",
        may_signal("kin", 1234, "sleep 5", 9999, [], cwd=ROOT, recorded="swiftpm-testing-helper --test-bundle-path x") is False)
    row("may_signal: a KIN process with its working directory elsewhere and nothing of the worktree on its command line is NOT signalled",
        may_signal("kin", 1234, "sleep 5", 9999, [], cwd="/tmp", recorded="sleep 5") is False)

    for pr in started:
        if pr.poll() is None:
            pr.kill()
        pr.wait()
    subprocess.run(["rm", "-rf", str(d), str(other_wt)])
    for l in rows:
        print(l, file=sys.stderr)
    print("capped_run selftest: " + ("PASS" if not failed else "FAIL: " + "; ".join(failed)))
    return 0 if not failed else 1


def main():
    args = sys.argv[1:]
    if args == ["--selftest"]:
        sys.exit(selftest())
    if "--" not in args or not args or not args[0].isdigit():
        sys.exit(__doc__)
    split = args.index("--")
    cap = int(args[0])
    grace, also, i = 15, [], 1
    while i < split:
        if args[i] == "--grace":
            grace = int(args[i + 1]); i += 2
        elif args[i] == "--also-match":
            if i + 1 >= split:
                sys.exit(__doc__)
            bad = check_also(args[i + 1])
            if bad:
                say(bad)
                sys.exit(2)
            also.append(args[i + 1]); i += 2
        else:
            sys.exit(__doc__)
    cmd = args[split + 1:]
    if not cmd:
        sys.exit(__doc__)
    sys.exit(run(cap, grace, also, cmd))


if __name__ == "__main__":
    main()
