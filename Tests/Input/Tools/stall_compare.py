#!/usr/bin/env python3
"""stall_compare.py LABEL_A A1.json [A2.json ...] -- LABEL_B B1.json [B2.json ...] [--flow stopcard] [--metrics trip_ms,card_ms,card_max,reopen_ms]

Two sets of `stall_report.py --blocks-json` files side by side (each file is the per-run block totals of one hold: the stalled milliseconds of the first trip open (trip_ms,
trip_max), of the first stop card (card_ms, card_max, card_over_250) and of a second trip open (reopen_ms)). Prints, per flow and metric, every run's value, the median, the worst,
and how many runs passed 250 ms in the first card. Pure reading.
"""
import json, statistics, sys

args = sys.argv[1:]
if "--" not in args:
    sys.exit(__doc__)
cut = args.index("--")
left, right = args[:cut], args[cut + 1:]
metrics = ["trip_ms", "trip_max", "card_ms", "card_max", "card_over_250"]
flow_filter = None
for opts in (left, right):
    for o in ("--flow", "--metrics"):
        if o in opts:
            i = opts.index(o)
            val = opts[i + 1]
            del opts[i:i + 2]
            if o == "--flow":
                flow_filter = val
            else:
                metrics = val.split(",")
la, lfiles = left[0], left[1:]
lb, rfiles = right[0], right[1:]


def load(files):
    rows = []
    for f in files:
        rows += json.load(open(f))
    return rows


A, B = load(lfiles), load(rfiles)
flows = sorted({r["flow"] for r in A + B})
if flow_filter:
    flows = [flow_filter]
for flow in flows:
    for m in metrics:
        va = [r[m] for r in A if r["flow"] == flow and (m not in ("card_ms", "card_max", "card_over_250") or flow == "stopcard")]
        vb = [r[m] for r in B if r["flow"] == flow and (m not in ("card_ms", "card_max", "card_over_250") or flow == "stopcard")]
        if not va or not vb:
            continue
        def line(label, v):
            return f"{label:<8s} n={len(v):>2d}  median {statistics.median(v):>7.0f}  worst {max(v):>5d}  best {min(v):>5d}  runs: {' '.join(str(x) for x in v)}"
        print(f"{flow} / {m}")
        print("  " + line(la, va))
        print("  " + line(lb, vb))
        if m != "card_over_250":
            print(f"  median change {statistics.median(vb) - statistics.median(va):+.0f} ms ({100 * (statistics.median(vb) - statistics.median(va)) / max(statistics.median(va), 1):+.0f}%)")
