#!/usr/bin/env python3
"""analyze_stalls.py PERFDIR : reads stalls-run*.txt (the probe's main-thread stall log) and prints, per run, the stalls over the threshold (length and when, ms
after the probe loaded: the app's launch), a table of what the main thread was doing in them (by the first frame in the app's own image, else by the system library
on top), and the app's own frames that were on top of a stall of 250 ms or more, demangled. A stall caused by the UI test itself shows XCTest or AX frames."""
import os, collections, glob, os, re, subprocess, sys

d = sys.argv[1]
THRESH = 250

def demangle(names):
    names = sorted(set(names))
    if not names: return {}
    p = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(names), capture_output=True, text=True)
    out = p.stdout.splitlines()
    return dict(zip(names, out)) if len(out) == len(names) else {n: n for n in names}

ROOTS = ("static IterIOSApp.$main()", "__debug_blank_executor_main", "main", "$s4Iter10IterIOSAppV5$mainyyFZ")

def is_root(sym):
    return sym in ROOTS or "IterIOSApp" in sym and "$main" in sym or sym.startswith("__debug_") or sym.startswith("start")

def classify(frames):
    """frames: [(image, symbol)] leaf first. -> (category, detail). The app's own code counts only when an app function that is not the program's entry
    point (every stack ends in `IterIOSApp.$main()`) is on the stack."""
    images = [i for i, _ in frames]
    for img, sym in frames:
        if (img.startswith("Iter") and "debug.dylib" in img or img in ("Iter",)) and not is_root(dm.get(sym, sym)):
            return "the app's own code", (img, sym)
    joined = " ".join(images)
    if any(i in ("AXRuntime", "UIAccessibility", "XCTAutomationSupport", "XCTestCore", "XCTest") for i in images): return "UI test / accessibility traffic", frames[0]
    if "VectorKit" in joined or "MapKit" in joined or "GeoServices" in joined: return "MapKit / VectorKit (map engine)", frames[0]
    if all(i in ("dyld", "libobjc.A.dylib") for i in images[:3]) or frames[0][0] == "dyld": return "image loading and class realisation (dyld, objc runtime)", frames[0]
    if any(i in ("SwiftUI", "AttributeGraph") for i in images): return "SwiftUI", frames[0]
    if any(i in ("QuartzCore", "UIKitCore", "CoreUI") for i in images): return "UIKit / Core Animation", frames[0]
    return "other", frames[0]

runs = collections.OrderedDict()
allsyms = []
for f in sorted(glob.glob(os.path.join(d, "stalls-run*.txt"))):
    txt = open(f, errors="replace").read()
    blocks = re.split(r"(?m)^stall-start ", txt)[1:]
    stalls = []
    for b in blocks:
        m = re.match(r"waited-ms=(\d+) at-ms=(\d+)", b)
        end = re.search(r"(?m)^stall-end ms=(\d+) at-ms=(\d+)", b)
        samples = []
        for smp in re.split(r"(?m)^sample ", b)[1:]:
            frames = re.findall(r"(?m)^  #\d+ \S+ (\S+) (\S+) \+ \d+$", smp)
            samples.append(frames); allsyms += [s for _, s in frames]
        stalls.append({"start": int(m.group(2)) if m else 0, "ms": int(end.group(1)) if end else int(m.group(1)) if m else 0, "samples": samples, "open": end is None})
    runs[os.path.basename(f)[len("stalls-"):-4]] = stalls
dm = demangle(allsyms)

cats = collections.Counter(); catms = collections.Counter(); own = collections.Counter(); ownms = collections.Counter()
print(f"Main-thread stalls: the main queue answered a ping more than {THRESH} ms late (probe in the app under test; {os.environ.get('ITER_INPUT_CONFIG', 'Debug')} build on the simulator on this Mac)")
print(f"{'run':16s}{'stalls':>7s}{'>=1s':>6s}{'longest ms':>12s}{'total ms':>10s}   stalls after the first 10 s of the launch")
for name, stalls in runs.items():
    late = [s for s in stalls if s["start"] > 10000]
    print(f"{name:16s}{len(stalls):>7d}{sum(1 for s in stalls if s['ms'] >= 1000):>6d}{max([s['ms'] for s in stalls] or [0]):>12d}{sum(s['ms'] for s in stalls):>10d}   {len(late)}" + (": " + ", ".join(f"{s['ms']} ms at {s['start']//1000} s" for s in late[:8]) if late else ""))
    for s in stalls:
        # one vote per stall: the category of its LONGEST-running sample set's first sample that names the app, else the first sample
        votes = [classify(fr) for fr in s["samples"] if fr]
        if not votes: continue
        pick = next((v for v in votes if v[0] == "the app's own code"), votes[0])
        cats[pick[0]] += 1; catms[pick[0]] += s["ms"]
        if pick[0] == "the app's own code":
            img, sym = pick[1]; label = dm.get(sym, sym)[:120]
            own[label] += 1; ownms[label] += s["ms"]
print()
print("What the main thread was doing in the stalls (one count per stall; a stall counts under the app's own code if any sample of it had an app frame):")
for c, n in cats.most_common():
    print(f"  {c:58s}{n:>4d} stalls  {catms[c]:>7d} ms")
if own:
    print()
    print("The app's own functions on top of those stalls (demangled), by total stall time:")
    for label, ms in ownms.most_common(12):
        print(f"  {ms:>6d} ms in {own[label]:>2d} stall(s): {label}")
