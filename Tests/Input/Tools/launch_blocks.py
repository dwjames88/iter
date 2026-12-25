#!/usr/bin/env python3
"""launch_blocks.py DIR --dsym DWARF_FILE [--min-ms 50] [--after-ms 2000] [--names NAME,...] : what the main thread was blocked on in each plain launch, from the stall logs of
`scripts/test-input-launch-ios.sh --plan early:montana:N` (the probe injected, its watchdog started at once; set ITER_LAUNCH_THRESHOLD_MS=50 for a 50 ms threshold).

Per launch (stalls-runN-*-early.txt with its console-runN-*-early.txt): the first frame, in ms after the process was exec'd (the console's `iter-launch: first-frame` line carries
its unix time; the probe's header carries the unix time of its clock and how long after exec it started), and every stall of at least --min-ms that began before the first frame or
within --after-ms of it: when it began (ms after exec, and relative to the first frame), how long it was, and what it was: the NAMED functions (default: MapController.init,
GoLaunchHooks, OneTimeNotices.init, LibraryModel.refresh) when any sample of that stall has one on its stack, else the innermost app frame of its samples (file:line from the dSYM),
else the leaf system frame ("no frame of ours"). A stall is attributed whole: a stall that holds two named functions is listed under both with the stall's length.
Then a table per named function over the launches: in how many launches, the containing stall's ms (median, min to max), and when it began."""
import collections, glob, os, re, statistics, sys
sys.dont_write_bytecode = True
import importlib.util
HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("sym", os.path.join(HERE, "symbolicate_stalls.py"))
sym = importlib.util.module_from_spec(spec); sys.argv, _argv = ["x"], sys.argv; spec.loader.exec_module(sym); sys.argv = _argv

DEFAULT_NAMES = ["MapController.init", "GoLaunchHooks", "OneTimeNotices.init", "LibraryModel.refresh"]
LINE = re.compile(r"(.*) \(in [^)]*\) \(([^()]*\.swift):(\d+)\)$")


def head_of(path):
    txt = open(path, errors="replace").read()
    m = re.search(r"probe-loaded pid=(\d+) threshold-ms=(\d+) t0-unix=([0-9.]+) since-exec-ms=(-?\d+)", txt)
    return (float(m.group(3)), int(m.group(4)), int(m.group(2))) if m else (None, 0, 0)


def first_frame_unix(console):
    if not os.path.exists(console): return None
    m = re.search(r"iter-launch: first-frame ms=\d+ t=([0-9.]+)", open(console, errors="replace").read())
    return float(m.group(1)) if m else None


def main():
    a = sys.argv[1:]
    if not a or "--dsym" not in a: sys.exit(__doc__)
    d, dwarf = a[0], a[a.index("--dsym") + 1]
    min_ms = int(a[a.index("--min-ms") + 1]) if "--min-ms" in a else 50
    after = int(a[a.index("--after-ms") + 1]) if "--after-ms" in a else 2000
    names = a[a.index("--names") + 1].split(",") if "--names" in a else DEFAULT_NAMES
    files = sorted(glob.glob(os.path.join(d, "stalls-run*-early.txt")), key=lambda f: int(re.search(r"run(\d+)", f).group(1)))
    parsed, need = {}, collections.defaultdict(set)
    for f in files:
        since, stalls = sym.parse_file(f)
        parsed[f] = stalls
        for s in stalls:
            for smp in s["samples"]:
                for fr in smp["frames"]:
                    if fr["base"] is not None and fr["image"] in sym.BUNDLE_IMAGES:
                        need[fr["base"]].add(fr["addr"] if fr["i"] == 0 else fr["addr"] - 1)
    res = {b: sym.atos(dwarf, b, list(ad)) for b, ad in need.items()}

    def frames_of(smp):   # [(function, file, line)] innermost first, app frames only
        out = []
        for fr in smp["frames"]:
            if fr["base"] is not None and fr["image"] in sym.BUNDLE_IMAGES:
                ad = fr["addr"] if fr["i"] == 0 else fr["addr"] - 1
                for l in res[fr["base"]].get(ad) or []:
                    m = LINE.match(l)
                    if m and m.group(1) != "main" and not re.search(r"\$main|\.main\(", m.group(1)):
                        out.append((re.sub(r"closure #\d+ in ", "", m.group(1)), os.path.basename(m.group(2)), m.group(3)))
        return out

    per_name = collections.defaultdict(list)   # name -> [(ms, began_after_exec, run)]
    others = []
    firsts = []
    print(f"launches: {len(files)}; stalls of {min_ms} ms or more that began before the first frame or within {after} ms after it\n")
    for f in files:
        run = int(re.search(r"run(\d+)", f).group(1))
        console = f.replace("stalls-", "console-")
        t0, since, thr = head_of(f)
        ffu = first_frame_unix(console)
        ff = round((ffu - (t0 - since / 1000.0)) * 1000) if (t0 and ffu) else None
        firsts.append(ff)
        print(f"launch {run}: probe loaded {since} ms after exec (threshold {thr} ms); first frame {ff} ms after exec")
        for s in parsed[f]:
            if s["ms"] < min_ms: continue
            if ff is not None and s["began"] > ff + after: continue
            rel = (s["began"] - ff) if ff is not None else None
            samples = [frames_of(smp) for smp in s["samples"]]
            texts = [" ".join(fn for fn, _, _ in fr) for fr in samples]
            hit = [n for n in names if any(n in t for t in texts)]
            if hit:
                what = "NAMED " + ", ".join(hit)
            else:
                inner = collections.Counter((fr[0][0], fr[0][1], fr[0][2]) for fr in samples if fr)
                if inner:
                    (fn, fl, ln), n = inner.most_common(1)[0]
                    what = f"{fn} ({fl}:{ln}) in {n} of {len(samples)} samples"
                else:
                    leafs = collections.Counter((smp["frames"][0]["sym"] or smp["frames"][0]["image"]) for smp in s["samples"] if smp["frames"])
                    what = "no frame of ours: " + (leafs.most_common(1)[0][0][:80] if leafs else "no sample")
            print(f"    began {s['began']:>5d} ms after exec ({'%+d ms vs the first frame' % rel if rel is not None else 'first frame unknown'}), {s['ms']:>4d} ms: {what}")
            for n in hit: per_name[n].append((s["ms"], s["began"], run))
            if not hit: others.append((s["ms"], run, what))
    known = [x for x in firsts if x is not None]
    if known:
        print(f"\nfirst frame after exec, {len(known)} launches: median {statistics.median(known):.0f} ms (min {min(known)}, max {max(known)})")
    print("\nnamed functions (the stall that held them, whole):")
    for n in names:
        v = per_name.get(n, [])
        if not v:
            print(f"  {n:<26s} in 0 of {len(files)} launches"); continue
        ms = [x[0] for x in v]; at = [x[1] for x in v]
        print(f"  {n:<26s} in {len({x[2] for x in v})} of {len(files)} launches: {statistics.median(ms):.0f} ms median ({min(ms)} to {max(ms)}), began {statistics.median(at):.0f} ms after exec ({min(at)} to {max(at)})")
    print("\nother stalls of ours or the system's, by what they were (count, ms median, max):")
    g = collections.defaultdict(list)
    for ms, run, what in others: g[re.sub(r" in \d+ of \d+ samples", "", what)].append(ms)
    for what, v in sorted(g.items(), key=lambda kv: -sum(kv[1])):
        print(f"  {len(v):>3d}x  {statistics.median(v):>5.0f} ms median, {max(v):>5d} max  {what}")


if __name__ == "__main__":
    main()
