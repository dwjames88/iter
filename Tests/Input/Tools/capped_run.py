#!/usr/bin/env python3
"""capped_run.py SECONDS [--grace N] [--also-match TEXT]... -- COMMAND [ARG...]

Runs COMMAND with a cap that is real. `timeout N cmd` sends TERM once; `xcrun simctl spawn` ignores TERM, so the cap never ended a run (seen 25 Dec: a run at
16 minutes under a 15-minute cap). This wrapper starts COMMAND in a session of its own (so everything it starts is in one process group), waits SECONDS, and past
that ends ONLY processes it can show are its own:

  1. the pids of that group (and, for each --also-match BUNDLE, a process whose command line contains BOTH "/Agents/xctest" and BUNDLE: the test agent a
     `simctl spawn` started inside a simulator shows on the host as `.../Agents/xctest ... BUNDLE`; never one of this process's own ancestors, such as the shell
     whose command line spells BUNDLE out), each one only after `ps -o command=` shows this worktree's path or `simctl` in its command line (a process that
     shows neither is reported and left alone);
  2. TERM to each; GRACE seconds (default 15); whatever is still there and still matches gets KILL.

Never a name or a pattern kill: pids it started, or found by the path of this worktree's own build products, each re-checked with ps just before the signal.
Output (stderr): one line per decision, starting "capped_run:". Exit status: COMMAND's own; 124 when the cap ended it (as `timeout` gives it), so a verdict that
maps 124 to FAIL (scripts/test-ios-package.sh, scripts/test-input-ios.sh) never reads a capped run as a pass.

--selftest   runs the wrapper on a fake runner that ignores TERM (a shell that traps it and a child that does too, one of them detached like a process a
             simulator starts) with a 3 s cap and a 2 s grace, and checks that every one of them is gone, that nothing else was signalled and that the status is 124.
"""
import os, signal, subprocess, sys, time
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
    return ROOT in command or "simctl" in command


def collect(group, also):
    found = {}
    rows = ps_table()
    skip = ancestors()   # this process and every process above it (the shell that spelled a bundle path out on its command line)
    for pid, pgid, command in rows:
        if pid in skip:
            continue
        if pgid == group or any(t and t in command and "/Agents/xctest" in command for t in also):
            found[pid] = command
    return found


def end(group, also, grace):
    targets = collect(group, also)
    if not targets:
        say("nothing of the run is left")
        return
    live = {}
    for pid, command in sorted(targets.items()):
        if mine(command):
            live[pid] = command
        else:
            say(f"left alone (its command line shows neither this worktree nor simctl): pid {pid}: {command[:120]}")
    for pid, command in live.items():
        now = command_of(pid)
        if now and mine(now):
            say(f"TERM pid {pid}: {now[:140]}")
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
    deadline = time.time() + grace
    while time.time() < deadline and any(command_of(p) for p in live):
        time.sleep(0.5)
    for pid in live:
        now = command_of(pid)
        if now and mine(now):
            say(f"KILL pid {pid} (still there {grace} s after TERM): {now[:140]}")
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
    unrelated = subprocess.Popen(["sleep", "30"], start_new_session=True)   # a stranger: must survive
    t0 = time.time()
    rc = run(3, 2, [f"{d}/fake.xctest"], ["/bin/bash", str(runner)])
    took = time.time() - t0
    time.sleep(1)
    left = [p for p, _, c in ps_table() if str(d) in c]
    stranger = unrelated.poll() is None
    unrelated.kill()
    unrelated.wait()
    ok = rc == 124 and not left and stranger and took < 3 + 2 + 8
    say(f"selftest: status {rc} after {took:.1f} s (cap 3, grace 2); processes of the fake run still alive: {left or 'none'}; the unrelated process was left alone: {stranger}")
    print("capped_run selftest: " + ("PASS" if ok else "FAIL"))
    subprocess.run(["rm", "-rf", str(d)])
    return 0 if ok else 1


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
            also.append(args[i + 1]); i += 2
        else:
            sys.exit(__doc__)
    cmd = args[split + 1:]
    if not cmd:
        sys.exit(__doc__)
    sys.exit(run(cap, grace, also, cmd))


if __name__ == "__main__":
    main()
