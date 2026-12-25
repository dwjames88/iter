#!/usr/bin/env python3
"""stall_report.py DIR --dsym DWARF_FILE [--repo REPO_ROOT] [--threshold-ms 100]

The report of `scripts/test-input-ios.sh stalls`: for every main-thread stall of every run in DIR, in which STEP of which flow it fell, how long it was, what kind it
was and where the main thread was; then a summary per flow and the question "did the app ever go more than 500 ms without answering?".

DIR holds, for each run, stalls-<flow>-run<N>.txt and console-<flow>-run<N>.txt (the injected probe, Tests/Input/Probe/InputProbe.c) and steps-<flow>-run<N>.txt
(`STEP name start=<unix s> end=<unix s> ok=<0|1>`, written by Tests/Input/iOS/InputStallsiOS.swift). A stall's wall-clock interval is the probe's t0-unix plus its
own clock: it began at (end-at-ms - ms) and ended at end-at-ms. The step is the one it overlaps most (a stall that overlaps none is "between A and B").

KINDS (by the frames the probe sampled every 50 ms; the first sample of a stall is taken when the main queue is already `threshold` ms late):
  app          at least one sample has a frame of the app's own image (Iter, or Iter.debug.dylib) other than the program's entry point. "Top frames" are the
               innermost app frames of the most common such stack, resolved with atos and the Release dSYM to function, file and line.
  test traffic the main thread was inside UIKit's accessibility machinery or the UI-test's own queries (XCTest, AX): the cost of being driven by XCUITest, not
               of the app. Shown, counted, and kept apart.
  system       no app frame and no test frame on the stack (dyld, the Swift runtime, SwiftUI, UIKit, MapKit alone): where it was is the leaf frames.
With --blocks-json FILE the per-run block totals are also written as JSON (Tests/Input/Tools/stall_compare.py compares two such files).
A stall with samples of more than one kind is assigned to `app` when any of its samples is, then `test traffic`, then `system`.

Limits, stated once: a sample is the stack 100 ms (the threshold) into the stall and every 50 ms after; a stall that ends before the first sample has no stack
(reported "no sample"). Probe and test clocks are both wall clock on this Mac; the step windows are good to a few tens of ms.
"""
import collections, glob, importlib.util, os, re, subprocess, sys

sys.dont_write_bytecode = True   # the import below must not leave a __pycache__ in the repository

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("symbolicate_stalls", os.path.join(HERE, "symbolicate_stalls.py"))
sym = importlib.util.module_from_spec(spec)
_argv, sys.argv = sys.argv, ["x"]
spec.loader.exec_module(sym)
sys.argv = _argv

ENTRY = re.compile(r"\$main|IterIOSApp\.main|^main\b|static IterIOSApp|UIApplicationMain")
FROZEN_MS = 500


def parse_stalls(path):
    txt = open(path, errors="replace").read()
    head = re.search(r"probe-loaded pid=(\d+) threshold-ms=(\d+) t0-unix=([0-9.]+) since-exec-ms=(-?\d+)", txt)
    if not head:
        return None, []
    t0, since = float(head.group(3)), int(head.group(4))
    out = []
    for b in re.split(r"(?m)^stall-start ", txt)[1:]:
        end = re.search(r"(?m)^stall-end ms=(\d+) at-ms=(\d+)", b)
        m = re.match(r"waited-ms=(\d+) at-ms=(\d+)", b)
        if not (m and end):
            continue
        ms, end_at = int(end.group(1)), int(end.group(2))
        samples = []
        for smp in re.split(r"(?m)^sample ", b)[1:]:
            frames = []
            for line in smp.splitlines()[1:]:
                f = sym.FRAME.match(line)
                if not f:
                    continue
                idx, addr, rest = int(f.group(1)), int(f.group(2), 16), f.group(3)
                bm = re.match(r"(\S+) base=(0x[0-9a-f]+)$", rest)
                sm = re.match(r"(\S+) (.+) \+ (\d+)$", rest)
                if rest == "?":
                    frames.append(dict(i=idx, addr=addr, image="?", sym=None, base=None))
                elif bm:
                    frames.append(dict(i=idx, addr=addr, image=bm.group(1), sym=None, base=int(bm.group(2), 16)))
                elif sm:
                    frames.append(dict(i=idx, addr=addr, image=sm.group(1), sym=sm.group(2), base=None))
            if frames:
                samples.append(frames)
        out.append(dict(ms=ms, start=t0 + (end_at - ms) / 1000.0, end=t0 + end_at / 1000.0, samples=samples, since_exec_ms=since, t0=t0))
    return t0, out


def parse_steps(path):
    rows = []
    if not os.path.exists(path):
        return rows
    for line in open(path):
        m = re.match(r"STEP (\S+) start=([0-9.]+) end=([0-9.]+) ok=(\d)", line.strip())
        if m:
            rows.append(dict(name=m.group(1), start=float(m.group(2)), end=float(m.group(3)), ok=m.group(4) == "1"))
    return rows


def step_of(stall, steps):
    a, b = stall["start"], stall["end"]
    best, best_overlap = None, 0.0
    for s in steps:
        ov = min(b, s["end"] + 0.05) - max(a, s["start"] - 0.05)
        if ov > best_overlap:
            best, best_overlap = s, ov
    if best:
        return best["name"]
    before = [s for s in steps if s["end"] <= a]
    after = [s for s in steps if s["start"] >= b]
    return f"between {before[-1]['name'] if before else 'the start'} and {after[0]['name'] if after else 'the end'}"


def repo_paths(repo):
    """basename -> relative path, only for names that are unique in the repository's Swift files."""
    try:
        files = subprocess.run(["git", "-C", repo, "ls-files", "*.swift"], capture_output=True, text=True).stdout.split()
    except Exception:
        return {}
    by = collections.defaultdict(list)
    for f in files:
        by[os.path.basename(f)].append(f)
    return {k: v[0] for k, v in by.items() if len(v) == 1}


def main():
    args = sys.argv[1:]
    if not args or "--dsym" not in args:
        sys.exit(__doc__)
    d = args[0]
    dwarf = args[args.index("--dsym") + 1]
    repo = args[args.index("--repo") + 1] if "--repo" in args else os.path.abspath(os.path.join(HERE, "..", "..", ".."))
    runs = {}
    for f in sorted(glob.glob(os.path.join(d, "stalls-*-run*.txt"))):
        tag = os.path.basename(f)[len("stalls-"):-4]
        t0, stalls = parse_stalls(f)
        runs[tag] = dict(t0=t0, stalls=stalls, steps=parse_steps(os.path.join(d, f"steps-{tag}.txt")), console=os.path.join(d, f"console-{tag}.txt"))
    if not runs:
        sys.exit(f"no stalls-<flow>-run<N>.txt in {d}")
    need = collections.defaultdict(set)
    names = []
    for r in runs.values():
        for s in r["stalls"]:
            for frames in s["samples"]:
                for fr in frames:
                    if fr["base"] is not None and fr["image"] in sym.BUNDLE_IMAGES:
                        need[fr["base"]].add(fr["addr"] if fr["i"] == 0 else fr["addr"] - 1)
                    elif fr["sym"]:
                        names.append(fr["sym"])
    resolved = {base: sym.atos(dwarf, base, list(a)) for base, a in need.items()}
    dm = sym.demangle(names)
    paths = repo_paths(repo)

    def app_labels(fr):
        a = fr["addr"] if fr["i"] == 0 else fr["addr"] - 1
        lines = resolved.get(fr["base"], {}).get(a) or []
        out = []
        for l in lines:
            m = re.match(r"(.*?) \(in [^)]*\) \(([^:()]+):(\d+)\)$", l)
            if m:
                f = m.group(2)
                out.append(f"{m.group(1)[:90]} ({paths.get(f, f)}:{m.group(3)})")
            else:
                out.append(re.sub(r" \(in [^)]*\)", "", l)[:110])
        return out or [f"{fr['image']} {hex(fr['addr'])} (not resolved)"]

    def sys_label(fr):
        if fr["sym"]:
            return f"{dm.get(fr['sym'], fr['sym'])[:90]} [{fr['image']}]"
        return f"{fr['image']} {hex(fr['addr'])}"

    def classify(frames):
        for fr in frames:
            if fr["image"] not in sym.BUNDLE_IMAGES and fr["sym"] and sym.AX_PAT.search(dm.get(fr["sym"], fr["sym"])):
                return "test traffic", [sys_label(fr)]
        app = []
        for fr in frames:
            if fr["image"] in sym.BUNDLE_IMAGES and (fr["base"] is not None or fr["sym"]):
                for l in app_labels(fr) if fr["base"] is not None else [dm.get(fr["sym"], fr["sym"])]:
                    if not ENTRY.search(l):
                        app.append(l)
        if app:
            real = [l for l in app if re.search(r"\(([^<:()]*[A-Za-z0-9_+]\.swift):[1-9]\d*\)$", l)]   # a frame with a file and a line, not <stdin>:0 or <compiler-generated>
            return "app", real or app
        return "system", None

    rows = []   # one per stall
    for tag, r in sorted(runs.items()):
        flow = tag.rsplit("-run", 1)[0]
        run = int(tag.rsplit("-run", 1)[1])
        cons = open(r["console"], errors="replace").read() if os.path.exists(r["console"]) else ""
        ff = re.search(r"iter-launch: first-frame ms=(\d+)", cons)
        r["first_frame"] = int(ff.group(1)) if ff else None
        for s in r["stalls"]:
            kinds = [classify(fr) for fr in s["samples"]]
            kind = "app" if any(k == "app" for k, _ in kinds) else ("test traffic" if any(k == "test traffic" for k, _ in kinds) else "system")
            top = None
            if kind in ("app", "test traffic"):
                cnt = collections.Counter(tuple(a[:3]) for k, a in kinds if k == kind and a)
                top = list(cnt.most_common(1)[0][0]) if cnt else None
            leaf = None
            if s["samples"]:
                leaves = [fr for fr in s["samples"][0] if fr["image"] not in sym.PLUMBING][:2] or s["samples"][0][:2]
                leaf = [sys_label(fr) if fr["image"] not in sym.BUNDLE_IMAGES else app_labels(fr)[0] for fr in leaves]
            step = step_of(s, r["steps"])
            since_launch_ms = int((s["start"] - r["t0"]) * 1000 + s["since_exec_ms"])   # ms after the process started
            before_ff = r["first_frame"] is not None and since_launch_ms < r["first_frame"]
            sample_info = []
            for fr_list, (k, a) in zip(s["samples"], kinds):
                lf = next((fr for fr in fr_list if fr["image"] not in sym.PLUMBING), fr_list[0])
                sample_info.append((k, a or [], app_labels(lf)[0] if lf["image"] in sym.BUNDLE_IMAGES else sys_label(lf)))
            rows.append(dict(flow=flow, run=run, tag=tag, step=step, ms=s["ms"], kind=kind, top=top, leaf=leaf, n=len(s["samples"]), at=since_launch_ms, before_ff=before_ff, sample_info=sample_info))

    print(f"== {d}")
    print(f"{len(runs)} runs; {sum(len(r['stalls']) for r in runs.values())} stalls over the threshold\n")
    print("== every stall (flow run | step | ms | kind | at ms after process start | where)")
    for x in rows:
        where = ""
        if x["n"] == 0:
            where = "no sample (it ended before the first one)"
        elif x["kind"] == "app" and x["top"]:
            where = (f"in {x['leaf'][0]}  |  from " if x["leaf"] else "") + " <- ".join(x["top"])
        elif x["kind"] == "test traffic" and x["top"]:
            where = " <- ".join(x["top"])
        elif x["leaf"]:
            where = " <- ".join(x["leaf"])
        print(f"{x['flow']:<10s} #{x['run']} | {x['step'][:42]:<42s} | {x['ms']:>5d} | {x['kind']:<12s} | {x['at']:>6d}{' (before the first frame)' if x['before_ff'] else ''} | {where[:330]}")

    print("\n== per flow: did the app ever go more than 500 ms without answering?")
    for flow in sorted({x["flow"] for x in rows} | {t.rsplit('-run', 1)[0] for t in runs}):
        fr = [x for x in rows if x["flow"] == flow]
        nruns = len([t for t in runs if t.rsplit("-run", 1)[0] == flow])
        after = [x for x in fr if not x["before_ff"]]
        line = f"{flow}: {nruns} runs, {len(fr)} stalls over {args[args.index('--threshold-ms') + 1] if '--threshold-ms' in args else 100} ms"
        for kind in ("app", "test traffic", "system"):
            k = [x for x in after if x["kind"] == kind]
            line += f"; {kind}: {len(k)}" + (f" (longest {max(x['ms'] for x in k)} ms)" if k else "")
        launch = [x for x in fr if x["before_ff"]]
        if launch:
            line += f"; before the first frame: {len(launch)} (longest {max(x['ms'] for x in launch)} ms)"
        print(line)
        long_after = [x for x in after if x["ms"] > FROZEN_MS]
        if long_after:
            for x in sorted(long_after, key=lambda x: -x["ms"]):
                print(f"    OVER {FROZEN_MS} ms: run {x['run']} step {x['step']}: {x['ms']} ms ({x['kind']})")
        else:
            print(f"    NEVER over {FROZEN_MS} ms after the first frame (the longest after it: {max([x['ms'] for x in after], default=0)} ms)")
        miss = [s["name"] for t, r in runs.items() if t.startswith(flow + "-run") for s in r["steps"] if not s["ok"]]
        if miss:
            print(f"    steps whose control never appeared: {', '.join(sorted(set(miss)))}")

    print("\n== where the stalled time went, by flow and step (all runs; test traffic left out). Share = of the samples taken in those stalls (50 ms apart) that had the function ANYWHERE on the stack (inclusive), so a function high on the stack shows what was being built; 'leaf' = the innermost frame, what was executing.")
    FN = re.compile(r"^(.*) \(([^()]*\.swift):(\d+)\)$")
    by = collections.defaultdict(list)
    for x in rows:
        if x["kind"] != "test traffic" or True:
            by[(x["flow"], re.sub(r"-\d+$", "", x["step"]))].append(x)
    for key, xs in sorted(by.items()):
        xs2 = [x for x in xs if x["kind"] != "test traffic"]
        if not xs2:
            continue
        samples = [(k, a, lf) for x in xs2 for (k, a, lf) in x["sample_info"] if k != "test traffic"]
        if not samples:
            continue
        inc, line_of, leafc = collections.Counter(), {}, collections.Counter()
        for k, a, lf in samples:
            funcs = set()
            for l in a:
                m = FN.match(l)
                if m:
                    f = (m.group(1)[:80], m.group(2)); funcs.add(f); line_of.setdefault(f, m.group(3))
            inc.update(funcs)
            leafc[lf[:90]] += 1
        stalled = sum(x["ms"] for x in xs2)
        nruns = len({x["run"] for x in xs2})
        print(f"{key[0]:<10s} | {key[1][:34]:<34s} | {len(xs2)} stalls in {nruns} of {len([t for t in runs if t.rsplit('-run', 1)[0] == key[0]])} runs, {stalled} ms in all, longest {max(x['ms'] for x in xs2)} ms, {len(samples)} samples")
        for (fn, path), n in inc.most_common(5):
            print(f"      {100 * n // len(samples):>3d}%  {fn} ({paths.get(os.path.basename(path), path)}:{line_of[(fn, path)]})")
        print("      leaf: " + "; ".join(f"{100 * n // len(samples)}% {l}" for l, n in leafc.most_common(3)))

    # ---- the two blocks a person feels, per run, and the share of the samples by FILE ----
    TRIP_STEPS = ("tap-trip", "Day-1-title")
    CARD_STEPS = ("tap-Logan-Pass-1", "card-1")
    CARD2_STEPS = ("tap-Logan-Pass-2", "card-2")   # the SECOND card of the stopcard flow: the block that comes back every time a card opens
    blocks = []
    for tag, r in sorted(runs.items()):
        flow, run = tag.rsplit("-run", 1)[0], int(tag.rsplit("-run", 1)[1])
        mine_ = [x for x in rows if x["tag"] == tag and not x["before_ff"] and x["kind"] != "test traffic"]
        trip = [x["ms"] for x in mine_ if x["step"] in TRIP_STEPS]
        card = [x["ms"] for x in mine_ if x["step"] in CARD_STEPS]
        card2 = [x["ms"] for x in mine_ if x["step"] in CARD2_STEPS]
        reopen = [x["ms"] for x in mine_ if x["step"] in ("reopen-tap", "reopen-title")]
        blocks.append(dict(card2_ms=sum(card2), card2_max=max(card2, default=0), flow=flow, run=run, reopen_ms=sum(reopen), reopen_max=max(reopen, default=0), trip_ms=sum(trip), trip_max=max(trip, default=0), card_ms=sum(card), card_max=max(card, default=0),
                           card_over_250=sum(1 for m in card if m > 250), trip_over_250=sum(1 for m in trip if m > 250), first_frame=r.get("first_frame")))
    if "--blocks-json" in args:
        import json
        json.dump(blocks, open(args[args.index("--blocks-json") + 1], "w"), indent=1)
    print("\n== the first trip open and the first stop card, per run: stalled ms over the block's steps (app and system stalls over the threshold; test traffic left out)")
    for b in blocks:
        if b["flow"] == "reopen":
            print(f"reopen     run {b['run']}: first trip open {b['trip_ms']:>4d} ms in total (longest single {b['trip_max']:>4d}); the SECOND open {b['reopen_ms']:>4d} ms (longest single {b['reopen_max']:>4d})")
        elif b["flow"] in ("flow1", "days121", "scrollday2", "stopcard"):
            print(f"{b['flow']:<10s} run {b['run']}: first trip open {b['trip_ms']:>4d} ms in total, longest single {b['trip_max']:>4d}" + (f"; second card {b['card2_ms']:>4d} ms in total, longest single {b['card2_max']:>4d}" if b["flow"] == "stopcard" else "") + (f"; first card {b['card_ms']:>4d} ms in total, longest single {b['card_max']:>4d}, over 250 ms: {b['card_over_250']}" if b["flow"] == "stopcard" else ""))
    FILE = re.compile(r"\(([^()]*\.swift):(\d+)\)$")
    def file_of(label):
        m = FILE.search(label)
        return paths.get(os.path.basename(m.group(1)), m.group(1)) if m else None
    for title, step_set, flows_ in (("the first trip open (steps tap-trip and Day-1-title; every flow)", TRIP_STEPS, None), ("the first stop card (steps tap-Logan-Pass-1 and card-1; stopcard)", CARD_STEPS, ("stopcard",)),
                                      ("the SECOND stop card (steps tap-Logan-Pass-2 and card-2; stopcard)", CARD2_STEPS, ("stopcard",))):
        smp = [(k, a) for x in rows if x["step"] in step_set and not x["before_ff"] and (flows_ is None or x["flow"] in flows_) for (k, a, lf) in x["sample_info"] for (k, a) in [(k, a)] if k != "test traffic"]
        if not smp:
            continue
        inc, own = collections.Counter(), collections.Counter()
        for k, a in smp:
            fs = [file_of(l) for l in a]
            fs = [f for f in fs if f]
            for f in set(fs):
                inc[f] += 1
            if fs:
                own[fs[0]] += 1
        print(f"\n== share of samples by FILE in {title}: {len(smp)} samples; 'on the stack' = any frame of the file anywhere, 'innermost' = the innermost app frame is in the file")
        for f, n in inc.most_common(14):
            print(f"  {100 * n // len(smp):>3d}% on the stack, {100 * own[f] // len(smp):>3d}% innermost  {f}")

    print("\n== the same stalls grouped: flow, step, innermost frame (counted over the runs; app and system kinds, test traffic last)")
    grp = collections.defaultdict(list)
    for x in rows:
        key = (x["flow"], re.sub(r"-\d+$", "", x["step"]), x["kind"], (x["top"][0] if x["top"] else (x["leaf"][0] if x["leaf"] else "no sample"))[:140])
        grp[key].append(x["ms"])
    order = {"app": 0, "system": 1, "test traffic": 2}
    for key, v in sorted(grp.items(), key=lambda kv: (kv[0][0], order[kv[0][2]], -max(kv[1]))):
        print(f"{key[0]:<10s} | {key[1][:36]:<36s} | {key[2]:<12s} | {len(v)}x, {min(v)}-{max(v)} ms | {key[3]}")


if __name__ == "__main__":
    main()
