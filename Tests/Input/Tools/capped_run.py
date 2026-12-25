#!/usr/bin/env python3
"""capped_run.py SECONDS [--grace N] [--also-match ABSOLUTE_PATH]... -- COMMAND [ARG...]

Runs COMMAND with a cap that is real. `timeout N cmd` sends TERM once; `xcrun simctl spawn` ignores TERM, so the cap never ended a run (seen 25 Dec: a run at
16 minutes under a 15-minute cap). This wrapper starts COMMAND in a session of its own (so everything it starts is in one process group), waits SECONDS, and past
that ends ONLY processes it can show are its own. There are two kinds, and each has its own rule, applied when the process is found AND again just before every signal
(`ps` is read afresh for that pid):

  GROUP   a process of the session this wrapper started (same process group). Signalled only while it is still in that group and its command line shows this
          worktree's path or `simctl`.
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
             and the pure rule (`strict_match`, `may_signal`) on a table of command lines. The last line is "capped_run selftest: PASS" or "FAIL: <rows>".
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
    """The GROUP allowance: this worktree's path or simctl in the command line."""
    return ROOT in command or "simctl" in command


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


def may_signal(kind, pgid, command, group, also):
    """The rule applied to what `ps` says NOW. kind is "group" or "match"."""
    if kind == "group":
        return pgid == group and mine(command)
    return any(strict_match(command, p) for p in also)


def collect(group, also):
    """{pid: (kind, command)}; a member of the group is "group" even when its command line also matches."""
    found = {}
    rows = ps_table()
    skip = ancestors()   # this process and every process above it (the shell that spelled a bundle path out on its command line)
    for pid, pgid, command in rows:
        if pid in skip:
            continue
        if pgid == group:
            found[pid] = ("group", command)
        elif any(strict_match(command, p) for p in also):
            found[pid] = ("match", command)
    return found


def end(group, also, grace):
    targets = collect(group, also)
    if not targets:
        say("nothing of the run is left")
        return
    live = {}
    for pid, (kind, command) in sorted(targets.items()):
        if may_signal(kind, group, command, group, also):   # found as a group member: its pgid is the group's by construction
            live[pid] = kind
        else:
            say(f"left alone (the {kind} rule is not met): pid {pid}: {command[:120]}")
    def alive_and_ours(pid):
        now = ps_one(pid)
        return now is not None and may_signal(live[pid], now[0], now[1], group, also), now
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
    runner = d / "runner.sh"
    # The runner ignores TERM, starts a child in its own group that ignores it too (a process a simulator would start), and prints a passing-looking summary.
    runner.write_text(f"#!/bin/bash\ntrap '' TERM\n( set -m; nohup /bin/bash {stubborn} {d}/fake.xctest >/dev/null 2>&1 & )\n"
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

    for pr in started:
        if pr.poll() is None:
            pr.kill()
        pr.wait()
    subprocess.run(["rm", "-rf", str(d)])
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
