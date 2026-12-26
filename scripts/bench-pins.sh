#!/bin/bash
# Pin-load benchmark: seeds N synthetic pins, pans the map along a scripted sine path for 6 seconds (-IterPanBench 6) and prints
# frame pacing: frames, fps, frame-interval median / p95 / max, hitches and "hitch ms per second" (Apple's hitch time ratio: under 5
# is good, over 10 is bad), and the seeding time. Release builds by default.
#   scripts/bench-pins.sh                       the current app's Find map (Mac render copy), N = 0 40 500 2000, 3 runs each
#   scripts/bench-pins.sh --probe               the new map layer instead (the map probe, -IterMapProbe YES; Rig/Shared/MapProbe.swift)
#   scripts/bench-pins.sh --probe --no-overlays the new map with no route, no stops and no area (-IterMapProbeRoute NO)
#   scripts/bench-pins.sh --gate                the P6 map gate in one session (BUILD-PLAN, Gates; docs/redesign/MAP-PERF.md): the
#                                               current app at 0 and 40 pins; the new map at 0, 40, 500 and 2,000 with the probe's
#                                               route and area overlays, and again with no overlays; 10,000 in both, for information;
#                                               3 runs each; then the verdict for (a) and (b) in each configuration
#   scripts/bench-pins.sh -n 5 500 2000         other sizes and run counts
#   scripts/bench-pins.sh --ios [--gate]        the iPhone app on the iOS Simulator (own simulator, see shot-ios.sh); the runtime is
#                                               ITER_IOS_RUNTIME (or ITER_SHOT_RUNTIME), default "iOS 27.2"
#   scripts/bench-pins.sh --debug --no-build    Debug builds, existing build
#   ITER_BENCH_EXTRA="-IterMapProbeRoute NO" scripts/bench-pins.sh --probe 2000
#                                               extra launch switches for every run (word-split), e.g. the probe's ablations
#   ITER_BENCH_APP=/path/Iter.app scripts/bench-pins.sh --no-build ...
#                                               a saved copy of the render copy instead of build/render-release (A/B runs; --no-build)
# Load: the 1-minute load average (`sysctl -n vm.loadavg`) is read before every run and printed beside it ("load1="), shown as the
# `load` column (the highest of a row's runs), and a verdict taken with any run of the rows it compares above 8 (ITER_BENCH_MAX_LOAD)
# is printed as DISTURBED: a figure taken while other builders and simulators run says nothing about the map, in either direction,
# because the current app's 40-pin baseline is disturbed too. Such a set guides; it is not a gate result.
# Mac: the render copy launched with `open -g -n`, its window below the desktop picture (as scripts/shot-mac.sh), so the map is
# composited and the display link runs. The window is never visible. It stops only its own process. iOS: shot-ios.sh --no-shot.
# What it measures and what not: Rig/Shared/PanBench.swift and MapDebugHandle.runPanBench (main-thread frame pacing from the
# display link while MapKit moves; no GPU time). The Mac window is 1280x820 points on a display whose scale is 1.0 here; refresh up
# to 120 Hz. With --probe the seeding is the map handle's own (no store is written; `seed ms` is the time to hand the pins to the
# map) and each run also prints the map's counters (`iter-probe: stats ...`). docs/redesign/MAP-PERF.md has the numbers.
# EXIT STATUS (the closing line of a --gate run, "GATE PASS|FAIL|DISTURBED|NO VERDICT", says the same):
#   0  a plain run finished; or --gate and every gate in every configuration PASSED on an undisturbed machine
#   1  --gate and a gate FAILED on an undisturbed machine; or a run could not be measured (the app did not start, no pan line); or --gate
#      could not compute a verdict (a row it compares is missing)
#   2  a usage error (unknown option)
#   3  --gate, no clean FAIL, but a verdict was taken with the 1-minute load above ITER_BENCH_MAX_LOAD: DISTURBED, the measurement is void,
#      neither a pass nor a fail; run it again when the machine is quiet. So `bench-pins.sh --gate && ...` continues only after a real PASS.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode.app (27.3 as measured in MAP-PERF.md), not the beta xcode-select points at; override from the environment
RENDER_ID="com.dwjames.iter.render"
PLATFORM=mac; RELEASE=1; BUILD=1; RUNS=3; SIZES=(); MODE=current; NOOVERLAYS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --ios) PLATFORM=ios ;;
    --mac) PLATFORM=mac ;;
    --debug) RELEASE=0 ;;
    --no-build) BUILD=0 ;;
    --probe) MODE=new ;;
    --no-overlays) NOOVERLAYS=1 ;;
    --gate) MODE=gate ;;
    -n) RUNS="${2:?-n needs a count}"; shift ;;
    [0-9]*) SIZES+=("$1") ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
[ ${#SIZES[@]} -gt 0 ] || SIZES=(0 40 500 2000)
COMMON=(-IterInMemoryStore YES -IterSampleDataEnabled YES -IterLocation 38.57,-109.55 -IterMapCamera 38.57,-109.55,0.5 -IterPanBench 6)
EXTRA_SWITCHES=(); [ -n "${ITER_BENCH_EXTRA:-}" ] && read -r -a EXTRA_SWITCHES <<< "$ITER_BENCH_EXTRA"
OUTFILE="$(mktemp "${TMPDIR:-/tmp}/iter-pins.XXXXXX")"
trap 'rm -f "$OUTFILE"' EXIT

# The runs: "variant size" pairs. Variants: `current` (the app's Find map), `new` (the map probe with its sample route, stops and
# searched area, so the map has overlays), `bare` (the map probe with no route, no stops and no area: no overlay at all).
PLAN=()
case "$MODE" in
  current) for n in "${SIZES[@]}"; do PLAN+=("current $n"); done ;;
  new) V=new; [ "$NOOVERLAYS" = 1 ] && V=bare; for n in "${SIZES[@]}"; do PLAN+=("$V $n"); done ;;
  gate) PLAN=("current 0" "current 40" "new 0" "new 40" "new 500" "new 2000" "bare 0" "bare 40" "bare 500" "bare 2000" "new 10000" "bare 10000") ;;
esac

# Every variant passes `-IterShell old` (the new interface is the app's default since 26 Dec): `current` is the OLD shell's Find map, and on the iPhone
# the map probe is only reached from the old branch of IterIOSApp (the Mac's probe window comes first, whatever the shell).
variant_switches() {
  case "$1" in
    current) echo "-IterShell old" ;;
    new) echo "-IterShell old -IterMapProbe YES" ;;
    bare) echo "-IterShell old -IterMapProbe YES -IterMapProbeRoute NO" ;;
  esac
  return 0
}

if [ "$PLATFORM" = mac ]; then
  if [ "$RELEASE" = 1 ]; then APP="${ITER_BENCH_APP:-$ROOT/build/render-release/Iter.app}"; CONFIG=Release; export ITER_DD="${ITER_DD:-build/DD-render-release}"; RARGS=(--release)
  else APP="$ROOT/build/render/Iter.app"; CONFIG=Debug; RARGS=(); fi
  export ITER_OUT="$APP"
  BIN="$APP/Contents/MacOS/Iter"
  if [ "$BUILD" = 1 ]; then "$ROOT/scripts/render.sh" ${RARGS[@]+"${RARGS[@]}"} || exit 1; fi
  [ -x "$BIN" ] || { echo "No render copy at $APP" >&2; exit 1; }
  ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
  [ "$ID" = "$RENDER_ID" ] || { echo "Refusing to launch: bundle id is '$ID', not $RENDER_ID" >&2; exit 1; }
  LABEL="Mac render copy ($CONFIG)"
  PID=""
  cleanup() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && kill "$PID" 2>/dev/null; rm -f "$OUTFILE"; return 0; }
  trap cleanup EXIT INT TERM
  LOG="$ROOT/build/bench-pins.log"
  one_run() { # variant n -> appends "variant|n|seed_ms|pan line|stats" to OUTFILE
    local variant="$1" n="$2"; : > "$LOG"
    local extra=(); [ "$n" != 0 ] && extra=(-IterSeedPins "$n")
    local vs; read -r -a vs <<< "$(variant_switches "$variant")"
    local before; before="$(pgrep -f "$BIN" || true)"
    open -g -n --stdout "$LOG" --stderr "$LOG" "$APP" --args "${COMMON[@]}" ${vs[@]+"${vs[@]}"} ${extra[@]+"${extra[@]}"} \
      ${EXTRA_SWITCHES[@]+"${EXTRA_SWITCHES[@]}"} -IterRenderWindow behind -IterAppearance light -IterWindowSize 1280x820 -IterSmokeQuitAfter 400
    PID=""
    for _ in $(seq 1 50); do
      for p in $(pgrep -f "$BIN" || true); do case " $before " in *" $p "*) ;; *) PID="$p" ;; esac; done
      [ -n "$PID" ] && break; sleep 0.2
    done
    [ -n "$PID" ] || { echo "the render copy did not start" >&2; return 1; }
    local line=""
    for _ in $(seq 1 3000); do
      line="$(grep -m1 '^iter-pan:' "$LOG" || true)"; [ -n "$line" ] && break
      kill -0 "$PID" 2>/dev/null || break; sleep 0.1
    done
    sleep 0.3   # the probe prints its counters right after the pan line
    kill "$PID" 2>/dev/null; for _ in $(seq 1 30); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done; PID=""
    [ -n "$line" ] || { echo "no pan line for $n pins; log tail:" >&2; tail -4 "$LOG" >&2; return 1; }
    record "$variant" "$n" "$line"
  }
else
  RUNTIME="${ITER_IOS_RUNTIME:-${ITER_SHOT_RUNTIME:-iOS 27.2}}"
  export ITER_SHOT_RUNTIME="$RUNTIME"
  LABEL="iPhone app on the $RUNTIME Simulator ($([ "$RELEASE" = 1 ] && echo Release || echo Debug))"
  SHOTARGS=(); [ "$RELEASE" = 1 ] && SHOTARGS+=(--release)
  LOG="$ROOT/build/shot-ios-iphone.log"
  FIRST=1
  one_run() {
    local variant="$1" n="$2" extra=(); [ "$n" != 0 ] && extra=(-IterSeedPins "$n")
    local vs; read -r -a vs <<< "$(variant_switches "$variant")"
    local b=(); { [ "$BUILD" = 0 ] || [ "$FIRST" = 0 ]; } && b=(--no-build); FIRST=0
    "$ROOT/scripts/shot-ios.sh" ${b[@]+"${b[@]}"} ${SHOTARGS[@]+"${SHOTARGS[@]}"} --no-shot --wait-for "iter-pan:" --timeout 300 iphone light /dev/null \
      "${COMMON[@]}" ${vs[@]+"${vs[@]}"} ${extra[@]+"${extra[@]}"} ${EXTRA_SWITCHES[@]+"${EXTRA_SWITCHES[@]}"} >/dev/null
    local line; line="$(grep -m1 '^iter-pan:' "$LOG" || true)"
    [ -n "$line" ] || { echo "no pan line for $n pins" >&2; return 1; }
    record "$variant" "$n" "$line"
  }
fi

load1() { sysctl -n vm.loadavg | awk '{print $2}'; }   # "{ 9.36 9.59 13.44 }" -> 9.36

record() { # variant n line: the store's seeding time (current app) or the probe's hand-over time, the load before the run, and the probe's counters
  local seed stats
  seed="$(sed -n 's/^iter-rig: seeded .* in \([0-9]*\) ms$/\1/p; s/^iter-probe: seeded .* total-ms=\([0-9.]*\).*$/\1/p' "$LOG" | head -1)"
  stats="$(grep -m1 '^iter-probe: stats' "$LOG" | sed 's/^iter-probe: stats //' || true)"
  echo "$1|$2|${seed:-0}|${RUN_LOAD:-0}|$3|$stats" >> "$OUTFILE"
}

echo "== $LABEL: pan benchmark, $RUNS run(s) each of: $(IFS=,; echo "${PLAN[*]}")${EXTRA_SWITCHES[*]:+ (extra switches: ${EXTRA_SWITCHES[*]})}"
for step in "${PLAN[@]}"; do
  read -r variant n <<< "$step"
  for r in $(seq 1 "$RUNS"); do
    RUN_LOAD="$(load1)"
    one_run "$variant" "$n" || exit 1
    IFS='|' read -r _ _ _ load line stats <<< "$(tail -1 "$OUTFILE")"
    echo "   $variant pins=$n run $r: load1=$load ${line#iter-pan: }"
    [ -n "$stats" ] && echo "      map: $stats"
  done
done
echo
BENCH_FILE="$OUTFILE" BENCH_LABEL="$LABEL" BENCH_MODE="$MODE" /usr/bin/python3 - <<'EOF'
import os, re, statistics, sys
rows = {}
for l in open(os.environ["BENCH_FILE"]):
    variant, n, seed, load, line, _ = l.rstrip("\n").split("|", 5)
    d = {k: float(v) for k, v in re.findall(r"([a-z0-9\-]+)=([\d.]+)", line.replace("interval-ms ", ""))}
    d["seed"] = float(seed)
    d["load"] = float(load)
    rows.setdefault((variant, int(n)), []).append(d)
names = {"current": "current app", "new": "new map", "bare": "new, no ovl"}
print(os.environ["BENCH_LABEL"] + ": median of runs, p95 also as min to max")
print(f"{'map':<12} {'pins':>5} {'drawn':>6} {'seed ms':>8} {'fps':>6} {'median':>7} {'p95':>6} {'p95 min..max':>13} {'max':>6} {'hitch ms/s':>11} {'main busy ms/s':>15} {'load1 max':>10}")
med = {}
for key in sorted(rows, key=lambda k: (["current", "new", "bare"].index(k[0]), k[1])):
    rs = rows[key]
    m = lambda k: statistics.median(r[k] for r in rs)
    p95s = [r["p95"] for r in rs]
    med[key] = m("p95")
    print(f"{names[key[0]]:<12} {key[1]:5d} {m('pins'):6.0f} {m('seed'):8.0f} {m('fps'):6.1f} {m('median'):7.1f} {m('p95'):6.1f} "
          f"{min(p95s):6.1f}..{max(p95s):<6.1f} {m('max'):6.1f} {m('hitch-ms-per-s'):11.1f} {m('main-busy-ms-per-s'):15.1f} {max(r['load'] for r in rs):10.1f}")
limit = float(os.environ.get("ITER_BENCH_MAX_LOAD", "8"))
load = lambda *keys: max((r["load"] for k in keys for r in rows.get(k, [])), default=0)
if os.environ["BENCH_MODE"] == "gate":
    old40 = med.get(("current", 40))
    print()
    verdicts = []   # (passed, disturbed) for every printed gate line
    for v, what in (("new", "with overlays"), ("bare", "no overlays")):
        new40, new2k = med.get((v, 40)), med.get((v, 2000))
        if None in (old40, new40, new2k): continue
        a = new2k <= old40
        b = new2k <= 1.5 * new40
        busiest = load(("current", 40), (v, 40), (v, 2000))
        verdicts += [(a, busiest > limit), (b, busiest > limit)]
        note = f" [DISTURBED: 1-minute load up to {busiest:.1f}, above {limit:g}; not a gate result]" if busiest > limit else f" [1-minute load up to {busiest:.1f}]"
        print(f"gate (a), {what}: new map at 2,000 pins p95 {new2k:.1f} ms vs current app at 40 pins {old40:.1f} ms: {'PASS' if a else 'FAIL'}{note}")
        print(f"gate (b), {what}: new map at 2,000 pins p95 {new2k:.1f} ms vs 1.5 x its own at 40 pins ({new40:.1f} x 1.5 = {1.5 * new40:.1f} ms): "
              f"{'PASS' if b else 'FAIL'} ({new2k / new40:.2f} x){note}")
    clean_fail = any(not ok and not disturbed for ok, disturbed in verdicts)
    if not verdicts: print("GATE NO VERDICT: the rows the gates compare (current app at 40; the new map at 40 and 2,000) are missing"); sys.exit(1)
    if clean_fail: print("GATE FAIL"); sys.exit(1)
    if any(disturbed for _, disturbed in verdicts): print(f"GATE DISTURBED: the 1-minute load went above {limit:g}; the figures are void, run again on a quiet machine"); sys.exit(3)
    print("GATE PASS")
EOF
