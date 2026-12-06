#!/bin/bash
# Launch timer: launches the Mac render copy HIDDEN (open -g -j -n) N times in Release and prints the median and spread of
# the launch to "first frame" and to "content ready", for the Find screen and for the seeded trip (-IterSeedTrip YES -IterSection trip).
#   scripts/bench-launch.sh                 10 launches of each, after one warm-up launch of each (not counted)
#   scripts/bench-launch.sh -n 20 --no-build
#   scripts/bench-launch.sh --debug         the Debug render copy instead (build/render, derived data build/DD-render)
# What is timed (Rig/Shared/LaunchTimer.swift, compiled into the render copy by render.sh):
#   from process start   the kernel's start time of the process to the app's own "first-frame" / "content-ready" line
#   from open            this script's clock before `open` to the same line (adds LaunchServices and process creation)
#   window-appeared      the first window's content onAppear: what the audit's -IterSmokeQuitAfter ready line waits for
#   first-frame          the first Core Animation commit after the window's content appeared
#   content-ready        what -IterSmokeQuitAfter calls ready (Find: the window has appeared; trip: its Build rows are loaded)
# The app quits itself 3 seconds after it is ready; this script stops only its own process if it does not. It never touches
# any other process and never launches the real app. Output ends with a table, and the raw per-launch numbers.
# Environment: ITER_DD / ITER_OUT as for render.sh (defaults here: build/DD-render-release, build/render-release/Iter.app).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
RENDER_ID="com.dwjames.iter.render"
N=10; BUILD=1; RELEASE=1
while [ $# -gt 0 ]; do
  case "$1" in
    -n) N="${2:?-n needs a count}"; shift ;;
    --no-build) BUILD=0 ;;
    --debug) RELEASE=0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
if [ "$RELEASE" = 1 ]; then
  APP="${ITER_OUT:-$ROOT/build/render-release/Iter.app}"; export ITER_OUT="$APP"; export ITER_DD="${ITER_DD:-build/DD-render-release}"; CONFIG=Release; RARGS=(--release)
else
  APP="${ITER_OUT:-$ROOT/build/render/Iter.app}"; export ITER_OUT="$APP"; CONFIG=Debug; RARGS=()
fi
BIN="$APP/Contents/MacOS/Iter"
if [ "$BUILD" = 1 ]; then "$ROOT/scripts/render.sh" ${RARGS[@]+"${RARGS[@]}"} || exit 1; fi
[ -x "$BIN" ] || { echo "No render copy at $APP (run without --no-build)" >&2; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
[ "$ID" = "$RENDER_ID" ] || { echo "Refusing to launch: bundle id is '$ID', not $RENDER_ID" >&2; exit 1; }
STRINGS="$(strings -a "$BIN" 2>/dev/null; [ -e "$APP/Contents/MacOS/Iter.debug.dylib" ] && strings -a "$APP/Contents/MacOS/Iter.debug.dylib" 2>/dev/null)"
case "$STRINGS" in *"first frame drawn"*) ;; *) echo "This build has no launch timer (rebuild with scripts/render.sh)" >&2; exit 1 ;; esac

export BENCH_APP="$APP" BENCH_BIN="$BIN" BENCH_N="$N" BENCH_CONFIG="$CONFIG"
exec /usr/bin/python3 - <<'EOF'
import os, re, subprocess, sys, time, statistics, tempfile

app, binp, n, config = os.environ["BENCH_APP"], os.environ["BENCH_BIN"], int(os.environ["BENCH_N"]), os.environ["BENCH_CONFIG"]
common = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterLocation", "38.39,-109.87", "-IterSmokeQuitAfter", "3"]
scenarios = [("Find screen", []), ("Seeded trip (-IterSeedTrip YES -IterSection trip)", ["-IterSeedTrip", "YES", "-IterSection", "trip"])]

def pids():
    out = subprocess.run(["pgrep", "-f", binp], capture_output=True, text=True).stdout.split()
    return set(int(p) for p in out)

def launch(extra):
    log = tempfile.NamedTemporaryFile(prefix="iter-bench-", suffix=".log", delete=False)
    log.close()
    before = pids()
    t0 = time.time()
    subprocess.run(["open", "-g", "-j", "-n", "--stdout", log.name, "--stderr", log.name, app, "--args"] + common + extra, check=True)
    pid = None
    deadline = time.time() + 15
    while time.time() < deadline and pid is None:
        new = pids() - before
        if new: pid = sorted(new)[-1]
        else: time.sleep(0.005)
    if pid is None: raise SystemExit("the render copy did not start")
    # wait until it quits by itself (ready + 3 s), else stop OUR pid only
    end = time.time() + 40
    while time.time() < end:
        try: os.kill(pid, 0)
        except ProcessLookupError: break
        time.sleep(0.05)
    else:
        os.kill(pid, 15); time.sleep(0.5)
    text = open(log.name).read()
    os.unlink(log.name)
    wa = re.search(r"iter-launch: window-appeared ms=(\d+) t=([\d.]+)", text)
    ff = re.search(r"iter-launch: first-frame ms=(\d+) t=([\d.]+)", text)
    cr = re.search(r"iter-launch: content-ready ms=(\d+) t=([\d.]+)(.*)", text)
    if not (wa and ff and cr): raise SystemExit("no launch lines in the log:\n" + text[-600:])
    return {"wa_proc": int(wa.group(1)), "wa_open": (float(wa.group(2)) - t0) * 1000, "ff_proc": int(ff.group(1)), "cr_proc": int(cr.group(1)),
            "ff_open": (float(ff.group(2)) - t0) * 1000, "cr_open": (float(cr.group(2)) - t0) * 1000, "detail": cr.group(3).strip()}

def stats(xs):
    xs = sorted(xs)
    q = statistics.quantiles(xs, n=4) if len(xs) >= 4 else [xs[0], statistics.median(xs), xs[-1]]
    return statistics.median(xs), xs[0], xs[-1], q[0], q[2]

print(f"Render copy: {app} ({config})  runs per screen: {n} (+1 warm-up, not counted)")
results = {}
for name, extra in scenarios:
    warm = launch(extra)
    time.sleep(1.0)
    runs = []
    for _ in range(n):
        runs.append(launch(extra))
        time.sleep(1.0)
    results[name] = runs
    print(f"\n{name}: warm-up cr_proc={warm['cr_proc']} ms; ready detail: {runs[0]['detail']}")
    for key, label in [("wa_proc", "window appeared, from process start"), ("wa_open", "window appeared, from open"), ("ff_proc", "first frame, from process start"), ("cr_proc", "content ready, from process start"),
                       ("ff_open", "first frame, from open"), ("cr_open", "content ready, from open")]:
        med, lo, hi, q1, q3 = stats([r[key] for r in runs])
        print(f"  {label:36s} median {med:7.0f} ms   min {lo:7.0f}   max {hi:7.0f}   quartiles {q1:6.0f} to {q3:6.0f}")
    print("  raw content-ready from process start (ms): " + ", ".join(str(r["cr_proc"]) for r in runs))
    print("  raw content-ready from open (ms):          " + ", ".join(f"{r['cr_open']:.0f}" for r in runs))
EOF
