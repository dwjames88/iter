#!/usr/bin/env python3
"""compare_perf.py LABEL_A DIR_A LABEL_B DIR_B : two performance runs (scripts/test-input-ios.sh perf) side by side.

Per world (the Montana launch and the Canyon launch) and per run: the app's own first-frame time (its console line, ms since process start), and the main-queue
stalls over the probe's threshold (count, longest, total, and how many came after the first frame); per step the test-clock medians. Medians are taken over the
runs; the first run of each is also shown on its own because a first launch after a build is slower than the rest. Pure reading: nothing is run."""
import glob, os, re, statistics, sys


def rows(d):
    out = {}
    p = os.path.join(d, "perf-rows.txt")
    if not os.path.exists(p):
        return out
    for line in open(p):
        m = re.match(r"INPUT-PERF run=(\d+) step=(\S+) ms=(\d+)(.*)", line.strip())
        if m and "MISSING" not in m.group(4):
            out.setdefault(m.group(2), {})[int(m.group(1))] = int(m.group(3))
    return out


def first_frames(d):
    out = {}
    for f in sorted(glob.glob(os.path.join(d, "console-run*.txt"))):
        m = re.match(r"console-run(\d+)-(\w+)\.txt", os.path.basename(f))
        txt = open(f, errors="replace").read()
        ff = re.search(r"first-frame ms=(\d+)", txt)
        if m and ff:
            out[(m.group(2), int(m.group(1)))] = int(ff.group(1))
    return out


def stalls(d):
    out = {}
    for f in sorted(glob.glob(os.path.join(d, "stalls-run*.txt"))):
        m = re.match(r"stalls-run(\d+)-(\w+)\.txt", os.path.basename(f))
        txt = open(f, errors="replace").read()
        if not m:
            continue
        ends = [(int(a), int(b)) for a, b in re.findall(r"stall-end ms=(\d+) at-ms=(\d+)", txt)]
        out[(m.group(2), int(m.group(1)))] = (ends, "probe-loaded" in txt)
    return out


def med(vals):
    vals = [v for v in vals if v is not None]
    return int(statistics.median(vals)) if vals else None


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    (la, da, lb, db) = sys.argv[1:5]
    sets = [(la, rows(da), first_frames(da), stalls(da)), (lb, rows(db), first_frames(db), stalls(db))]
    print(f"{'':44s}" + "".join(f"{lab:>30s}" for lab, *_ in sets))
    print(f"{'':44s}" + "".join(f"{'run1 / median, or one value per run':>30s}" for _ in sets))

    def line(name, fn):
        cells = []
        for lab, r, ff, st in sets:
            v = fn(r, ff, st)
            cells.append(f"{v:>30s}")
        print(f"{name:44s}" + "".join(cells))

    for world in ("montana", "canyon"):
        def ff_cell(r, ff, st, world=world):
            vals = {run: v for (w, run), v in ff.items() if w == world}
            return f"{vals.get(1, '-')} / {med(vals.values())}" if vals else "-"
        line(f"first frame, {world} launch (app's own, ms)", ff_cell)
    for step, name in (("montana-launch-returned", "Montana launch returned (test clock, ms)"), ("montana-home-row-exists", "Home row present (ms from launch call)"),
                       ("open-trip-to-Day-1-title", "tap the trip -> Day 1 title (ms)"), ("choose-Day-2-to-its-title", "choose Day 2 -> its title (ms)"),
                       ("canyon-search-field-exists", "search field present (ms)"), ("search-to-results-count", "search -> results (ms)"),
                       ("open-place-card-to-Add-to-Trip", "tap a result -> place card (ms)")):
        def cell(r, ff, st, step=step):
            v = r.get(step, {})
            return f"{v.get(1, '-')} / {med(v.values())}" if v else "-"
        line(name, cell)
    for world in ("montana", "canyon"):
        def n_cell(r, ff, st, world=world):
            runs = {run: e for (w, run), (e, _) in st.items() if w == world}
            return " ".join(str(len(runs[k])) for k in sorted(runs)) or "-"
        line(f"stalls >250 ms per run, {world} (count)", n_cell)
        def long_cell(r, ff, st, world=world):
            runs = {run: e for (w, run), (e, _) in st.items() if w == world}
            return " ".join(str(max((m for m, _ in runs[k]), default=0)) for k in sorted(runs)) or "-"
        line(f"  longest stall per run, {world} (ms)", long_cell)
        def after_cell(r, ff, st, world=world):
            frames = {run: v for (w, run), v in ff.items() if w == world}
            runs = {run: e for (w, run), (e, _) in st.items() if w == world}
            return " ".join(str(sum(1 for m, at in runs[k] if at - m >= frames.get(k, 0))) for k in sorted(runs)) or "-"
        line(f"  of them that began after the first frame, {world}", after_cell)
    line("probe loaded in every launch", lambda r, ff, st: "yes" if st and all(l for _, l in st.values()) else ("no" if st else "-"))


if __name__ == "__main__":
    main()
