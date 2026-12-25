#!/usr/bin/env python3
"""sim_guard_selftest.py: RULES-W1 rule I made structural. No simulator, no real sim.lock, nothing booted: it reads the scripts and runs one shell function under a made-up HOME.

(1) THE WALK. Every file under scripts/ that mentions `simctl` is read. A DEVICE CALL is any `simctl <verb>` outside a comment whose verb is not `list`, `help` or `bootstatus`
    (so create, boot, shutdown, spawn, launch, terminate, install, uninstall, erase, delete, privacy, ui, io, status_bar, location, ... are all device calls). A script with a device call must
    (a) source scripts/rig-sim.sh and (b) call `sim_lock_guard` at the start of a line, in that order, BOTH before its first device call. The report lists, for each such script, the
    line of the source, of the guard and of the first device call.
(2) THE RED ROWS, built in: a fixture with a device call and no guard, one with the guard after the call, one with the guard but no source of rig-sim.sh: each must be reported as failing;
    and every real script is re-read with its `sim_lock_guard` lines deleted: each must then fail.
(3) THE FUNCTION. `sim_lock_guard` is cut out of scripts/rig-sim.sh and run, under bash and under zsh (test-ios-package.sh is zsh), with HOME set to a made-up folder: no lock, another lane's
    lock, no lane given, the lane's own lock, a lane that is only a prefix of the owner's first word. Must give 9, 9, 9, 0, 9 and the message must name the script.
Prints "sim_guard_selftest: PASS" or "sim_guard_selftest: FAIL: <rows>".
"""
import os, re, subprocess, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SCRIPTS = ROOT / "scripts"
DEVICE = re.compile(r"\bsimctl\s+(?!(?:list|help|bootstatus)\b)([a-z_]+)")
GUARD = re.compile(r"^\s*sim_lock_guard(?:\s|$)")
SOURCE = re.compile(r"^\s*\.\s+\S*rig-sim\.sh")


def code_of(line):
    """The line without a trailing comment: a `#` that starts a word and is outside quotes ends the code."""
    q = None
    for i, c in enumerate(line):
        if q:
            if c == q: q = None
        elif c in "\"'":
            q = c
        elif c == "#" and (i == 0 or line[i - 1] in " \t"):
            return line[:i]
    return line


def analyse(text):
    """(source_line, first_guard_line, first_device_line, verb, uncovered) with 1-based lines, None when absent. `uncovered` lists the device calls with no guard BEFORE them at an indent no
    deeper than their own (a guard inside an `if` does not cover a call after the `if` at top level; one at top level covers everything below it). A TEXT check, not a flow analysis: it does not
    know blocks, so a guard in one `if` at an indent also counts for a call in a later `if` at that indent; a script with modes puts ONE guard at top level before them all."""
    src = verb = None
    guards, devs = [], []
    for n, raw in enumerate(text.splitlines(), 1):
        line = code_of(raw)
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        if src is None and SOURCE.match(line): src = n
        if GUARD.match(line): guards.append((n, indent))
        m = DEVICE.search(line)
        if m:
            before = line[:m.start()]
            if not re.search(r"\b(echo|print|printf)\b[^|;&]*[\"']", before):   # a mention inside an echo/print message is text, not a call
                devs.append((n, indent, m.group(1)))
    uncovered = [(n, v) for n, ind, v in devs if not any(g < n and gi <= ind for g, gi in guards)]
    return src, (guards[0][0] if guards else None), (devs[0][0] if devs else None), (devs[0][2] if devs else None), uncovered


def verdict(src, guard, dev, uncovered=()):
    """None when the script is fine, else why not."""
    if dev is None:
        return None
    if guard is None: return "a device call and no sim_lock_guard"
    if guard >= dev: return f"sim_lock_guard (line {guard}) is not before the first device call (line {dev})"
    if src is None or src >= guard: return "rig-sim.sh is not sourced before sim_lock_guard"
    if uncovered: return "device calls with no guard before them at their own indent or shallower: " + ", ".join(f"line {n} ({v})" for n, v in uncovered)
    return None


def main():
    rows, failed = [], []

    def row(name, ok, detail=""):
        rows.append(f"  {'ok  ' if ok else 'FAIL'} {name}{(': ' + detail) if detail else ''}")
        if not ok: failed.append(name)

    # (1) the walk
    table = []
    for p in sorted(SCRIPTS.rglob("*")):
        if not p.is_file(): continue
        try: text = p.read_text()
        except (UnicodeDecodeError, OSError): continue
        if "simctl" not in text: continue
        src, guard, dev, verb, unc = analyse(text)
        rel = str(p.relative_to(ROOT))
        why = verdict(src, guard, dev, unc)
        if dev is not None:
            table.append((rel, src, guard, dev, verb))
            row(f"{rel}: a device call ({verb}, line {dev}) has the guard (line {guard}) and the source (line {src}) before it", why is None, why or "")
        # (2b) the same script with its guard deleted must fail
        if dev is not None:
            stripped = "\n".join("" if GUARD.match(l) else l for l in text.splitlines())
            s2, g2, d2, _, u2 = analyse(stripped)
            row(f"{rel}: with its sim_lock_guard lines deleted it is reported", verdict(s2, g2, d2, u2) is not None)
    row("at least five scripts make device calls (the walk found them)", len(table) >= 5, f"{len(table)} found")

    # (2a) fixtures
    fix = {
        "a device call and no guard": "xcrun simctl boot \"$U\"\n",
        "the guard after the device call": ". \"$ROOT/scripts/rig-sim.sh\"\nxcrun simctl shutdown all\nsim_lock_guard\n",
        "the guard without sourcing rig-sim.sh": "sim_lock_guard\nxcrun simctl create A B C\n",
        "a device call in a comment only": "# xcrun simctl boot X\necho hi\n",
        "a guard inside an if that a later top-level device call is not under": ". \"$ROOT/scripts/rig-sim.sh\"\nif [ -z \"$U\" ]; then\n  sim_lock_guard\n  xcrun simctl create A B C\nfi\nxcrun simctl boot \"$U\"\n",
    }
    for name, text in fix.items():
        src, guard, dev, _, unc = analyse(text)
        bad = verdict(src, guard, dev, unc) is not None
        row(f"fixture, {name}: " + ("reported" if name != "a device call in a comment only" else "not reported"), bad == (name != "a device call in a comment only"))
    src, guard, dev, _, unc = analyse(". \"$ROOT/scripts/rig-sim.sh\"\nsim_lock_guard\nxcrun simctl boot \"$U\"\nxcrun simctl list devices\n")
    row("fixture, source then guard then a device call: passes", verdict(src, guard, dev, unc) is None)
    src, guard, dev, _, unc = analyse("xcrun simctl list devices -j\nxcrun simctl bootstatus X\n")
    row("fixture, only list and bootstatus: no device call", dev is None)

    # (3) the function, under bash and zsh
    text = (SCRIPTS / "rig-sim.sh").read_text()
    m = re.search(r"^sim_lock_guard\(\) \{\n.*?\n\}\n", text, re.S | re.M)
    row("scripts/rig-sim.sh defines sim_lock_guard", m is not None)
    if m:
        fn = m.group(0)
        for shell in ("bash", "zsh"):
            if subprocess.run(["which", shell], capture_output=True).returncode != 0:
                row(f"{shell} is present", False); continue
            results = []
            for case in ("nolock", "other", "nolane", "own", "prefix"):
                home = tempfile.mkdtemp(prefix="simguard-")
                lock = Path(home) / "Developer/claude/iter-rebuild/sim.lock"
                lane = "input-rig"
                if case != "nolock":
                    lock.mkdir(parents=True)
                    (lock / "owner").write_text(("other-lane" if case == "other" else "input-rig") + " 1234 2026-12-25T12:00:00Z via take.sh\n")
                if case == "nolane": lane = ""
                if case == "prefix": lane = "input"
                env = {"HOME": home, "PATH": os.environ["PATH"]}
                if lane: env["ITER_SIM_LANE"] = lane
                script = Path(home) / "caller.sh"
                script.write_text(fn + "\nsim_lock_guard\necho PASSED-THE-GUARD\n")
                r = subprocess.run([shell, str(script)], capture_output=True, text=True, env=env)
                named = "caller.sh" in r.stderr
                results.append((case, r.returncode, named if r.returncode else True, "PASSED-THE-GUARD" in r.stdout))
                subprocess.run(["rm", "-rf", home])
            want = {"nolock": 9, "other": 9, "nolane": 9, "own": 0, "prefix": 9}
            ok = all(rc == want[c] and named and ((c == "own") == passed) for c, rc, named, passed in results)
            row(f"sim_lock_guard under {shell}: no lock, another lane's lock, no lane, own lock, a lane that is a prefix -> 9 9 9 0 9, the refusal names the script", ok,
                " ".join(f"{c}={rc}" for c, rc, _, _ in results))

    width = max((len(t[0]) for t in table), default=10)
    print("device-calling scripts under scripts/ (source of rig-sim.sh, sim_lock_guard, first device call):")
    for rel, src, guard, dev, verb in table:
        print(f"  {rel:<{width}}  source line {src!s:>4}  guard line {guard!s:>4}  first device call line {dev!s:>4} ({verb})")
    for l in rows: print(l)
    print("sim_guard_selftest: " + ("PASS" if not failed else "FAIL: " + "; ".join(failed)))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
