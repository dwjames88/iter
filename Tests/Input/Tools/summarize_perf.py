#!/usr/bin/env python3
"""summarize_perf.py PERFDIR : reads perf-rows.txt (INPUT-PERF lines), console-run*.txt (the app's console) and stalls-run*.txt (the probe's stall log)
and prints the table: per step the runs' values, median, min, max; first-frame and content-ready from the app's own launch lines; every main-thread stall
over the threshold with the frames the main thread was in (Swift names demangled)."""
import glob, os, re, statistics, subprocess, sys

d = sys.argv[1]
rows = {}
order = []
missing = []
p = os.path.join(d, "perf-rows.txt")
if os.path.exists(p):
    for line in open(p):
        m = re.match(r"INPUT-PERF run=(\d+) step=(\S+) ms=(\d+)(.*)", line.strip())
        if not m:
            continue
        run, step, ms, rest = int(m.group(1)), m.group(2), int(m.group(3)), m.group(4)
        if "MISSING" in rest:
            missing.append((run, step)); continue
        if step not in rows:
            rows[step] = {}; order.append(step)
        rows[step][run] = ms
runs = sorted({r for s in rows.values() for r in s})
print("Timings in ms, test clock (includes XCUITest's own snapshot cost), simulator on this Mac, not a phone")
print(f"{'step':40s}" + "".join(f"{'run'+str(r):>8s}" for r in runs) + f"{'median':>9s}{'min':>8s}{'max':>8s}")
for s in order:
    vals = [rows[s].get(r) for r in runs]
    present = [v for v in vals if v is not None]
    print(f"{s:40s}" + "".join(f"{(v if v is not None else '-'):>8}" for v in vals) + f"{int(statistics.median(present)):>9d}{min(present):>8d}{max(present):>8d}")
if missing:
    print("MISSING (the step never appeared):", ", ".join(f"run{r}:{s}" for r, s in missing))

print()
print("App's own launch lines (ms since process start, from its console file):")
for f in sorted(glob.glob(os.path.join(d, "console-run*.txt"))):
    txt = open(f, errors="replace").read()
    lines = [l for l in txt.splitlines() if l.startswith("iter-launch:")]
    print(f"  {os.path.basename(f)}: {len(txt.splitlines())} console lines; " + ("; ".join(re.sub(r" t=\S+", "", l.replace('iter-launch: ', '')) for l in lines) or "no iter-launch lines"))

def demangle(names):
    if not names:
        return {}
    p = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(names), capture_output=True, text=True)
    out = p.stdout.splitlines()
    return dict(zip(names, out)) if len(out) == len(names) else {n: n for n in names}

print()
print("Main-thread stalls over the threshold (a ping to the main queue answered late), from the probe:")
total = 0
for f in sorted(glob.glob(os.path.join(d, "stalls-run*.txt"))):
    txt = open(f, errors="replace").read()
    ends = re.findall(r"stall-end ms=(\d+) at-ms=(\d+)", txt)
    loaded = re.search(r"probe-loaded pid=(\d+) threshold-ms=(\d+)", txt)
    print(f"  {os.path.basename(f)}: probe {'loaded' if loaded else 'NOT LOADED'}, {len(ends)} stall(s)" + (": " + ", ".join(f"{m} ms at {a} ms" for m, a in ends) if ends else ""))
    total += len(ends)
    # Group the samples of each stall.
    blocks = re.split(r"(?m)^stall-start ", txt)[1:]
    syms = sorted({m for b in blocks for m in re.findall(r"^  #\d+ \S+ \S+ (\S+) \+ \d+$", b, re.M)})
    dm = demangle(syms)
    for b in blocks:
        head = b.splitlines()[0]
        print(f"    stall {head}")
        samples = re.split(r"(?m)^sample ", b)[1:]
        for i, smp in enumerate(samples[:3]):
            frames = re.findall(r"^  #(\d+) \S+ (\S+) (\S+) \+ \d+$", smp, re.M)
            top = [f"{img}:{dm.get(sym, sym)[:110]}" for _, img, sym in frames[:6]]
            print(f"      sample {i+1}: " + " <- ".join(top))
print(f"  total stalls over the threshold: {total}")
