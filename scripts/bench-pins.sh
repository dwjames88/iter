#!/bin/bash
# Pin-load benchmark: seeds N synthetic saved places on the Find map (-IterSeedPins N), pans the map along a scripted sine path for
# 6 seconds (-IterPanBench 6) and prints frame pacing: frames, fps, frame-interval median / p95 / max, hitches and "hitch ms per
# second" (Apple's hitch time ratio: under 5 is good, over 10 is bad), and the seeding time. Release builds by default.
#   scripts/bench-pins.sh                       Mac render copy, N = 0 40 500 2000, 3 runs each
#   scripts/bench-pins.sh -n 5 500 2000         other sizes and run counts
#   scripts/bench-pins.sh --ios                 the iPhone app on the iOS 27.2 Simulator (own simulator, see shot-ios.sh)
#   scripts/bench-pins.sh --debug --no-build    Debug builds, existing build
# Mac: the render copy launched with `open -g -n`, its window below the desktop picture (as scripts/shot-mac.sh), so the map is
# composited and the display link runs. The window is never visible. It stops only its own process. iOS: shot-ios.sh --no-shot.
# What it measures and what not: Rig/Shared/PanBench.swift (main-thread frame pacing from the display link while MapKit moves;
# no GPU time). The Mac window is 1280x820 points on a display whose scale is 1.0 here; refresh up to 120 Hz.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
RENDER_ID="com.dwjames.iter.render"
PLATFORM=mac; RELEASE=1; BUILD=1; RUNS=3; SIZES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --ios) PLATFORM=ios ;;
    --mac) PLATFORM=mac ;;
    --debug) RELEASE=0 ;;
    --no-build) BUILD=0 ;;
    -n) RUNS="${2:?-n needs a count}"; shift ;;
    [0-9]*) SIZES+=("$1") ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
[ ${#SIZES[@]} -gt 0 ] || SIZES=(0 40 500 2000)
COMMON=(-IterInMemoryStore YES -IterSampleDataEnabled YES -IterLocation 38.57,-109.55 -IterMapCamera 38.57,-109.55,0.5 -IterPanBench 6)
OUTFILE="$(mktemp "${TMPDIR:-/tmp}/iter-pins.XXXXXX")"
trap 'rm -f "$OUTFILE"' EXIT

if [ "$PLATFORM" = mac ]; then
  if [ "$RELEASE" = 1 ]; then APP="$ROOT/build/render-release/Iter.app"; CONFIG=Release; export ITER_DD="${ITER_DD:-build/DD-render-release}"; RARGS=(--release)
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
  one_run() { # n -> appends "seed_ms|pan line" to OUTFILE
    local n="$1" log="$ROOT/build/bench-pins.log"; : > "$log"
    local extra=(); [ "$n" != 0 ] && extra=(-IterSeedPins "$n")
    local before; before="$(pgrep -f "$BIN" || true)"
    open -g -n --stdout "$log" --stderr "$log" "$APP" --args "${COMMON[@]}" ${extra[@]+"${extra[@]}"} -IterRenderWindow behind -IterAppearance light -IterWindowSize 1280x820 -IterSmokeQuitAfter 400
    PID=""
    for _ in $(seq 1 50); do
      for p in $(pgrep -f "$BIN" || true); do case " $before " in *" $p "*) ;; *) PID="$p" ;; esac; done
      [ -n "$PID" ] && break; sleep 0.2
    done
    [ -n "$PID" ] || { echo "the render copy did not start" >&2; return 1; }
    local line=""
    for _ in $(seq 1 3000); do
      line="$(grep -m1 '^iter-pan:' "$log" || true)"; [ -n "$line" ] && break
      kill -0 "$PID" 2>/dev/null || break; sleep 0.1
    done
    local seed; seed="$(sed -n 's/^iter-rig: seeded .* in \([0-9]*\) ms$/\1/p' "$log" | head -1)"
    kill "$PID" 2>/dev/null; for _ in $(seq 1 30); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done; PID=""
    [ -n "$line" ] || { echo "no pan line for $n pins; log tail:" >&2; tail -4 "$log" >&2; return 1; }
    echo "${seed:-0}|$line" >> "$OUTFILE"
  }
else
  LABEL="iPhone app on the iOS 27.2 Simulator ($([ "$RELEASE" = 1 ] && echo Release || echo Debug))"
  SHOTARGS=(); [ "$RELEASE" = 1 ] && SHOTARGS+=(--release)
  FIRST=1
  one_run() {
    local n="$1" extra=(); [ "$n" != 0 ] && extra=(-IterSeedPins "$n")
    local b=(); { [ "$BUILD" = 0 ] || [ "$FIRST" = 0 ]; } && b=(--no-build); FIRST=0
    local line; line="$("$ROOT/scripts/shot-ios.sh" ${b[@]+"${b[@]}"} ${SHOTARGS[@]+"${SHOTARGS[@]}"} --no-shot --wait-for "iter-pan:" --timeout 300 iphone light /dev/null "${COMMON[@]}" ${extra[@]+"${extra[@]}"} | grep '^iter-pan:' | head -1)"
    local seed; seed="$(sed -n 's/^iter-rig: seeded .* in \([0-9]*\) ms$/\1/p' "$ROOT/build/shot-ios-iphone.log" | head -1)"
    [ -n "$line" ] || { echo "no pan line for $n pins" >&2; return 1; }
    echo "${seed:-0}|$line" >> "$OUTFILE"
  }
fi

echo "== $LABEL: pan benchmark, $RUNS run(s) per size, sizes: ${SIZES[*]}"
for n in "${SIZES[@]}"; do
  for r in $(seq 1 "$RUNS"); do
    one_run "$n" || exit 1
    echo "   pins=$n run $r: $(tail -1 "$OUTFILE" | sed 's/^[0-9]*|iter-pan: //')"
  done
done
echo
BENCH_FILE="$OUTFILE" BENCH_LABEL="$LABEL" /usr/bin/python3 - <<'EOF'
import os, re, statistics
rows = {}
for l in open(os.environ["BENCH_FILE"]):
    seed, line = l.rstrip("\n").split("|", 1)
    d = dict(re.findall(r"([a-z0-9\-]+)=([\d.]+)", line.replace("interval-ms ", "")))
    d["seed"] = float(seed)
    rows.setdefault(int(d["pins"]), []).append(d)
print(os.environ["BENCH_LABEL"] + " (median of runs)")
print(f"{'pins':>6} {'seed ms':>8} {'fps':>6} {'frame ms median':>16} {'p95':>7} {'max':>7} {'hitches':>8} {'hitch ms/s':>11} {'main busy ms/s':>15}")
for n in sorted(rows):
    m = lambda k: statistics.median(float(r[k]) for r in rows[n])
    print(f"{n:6d} {m('seed'):8.0f} {m('fps'):6.1f} {m('median'):16.1f} {m('p95'):7.1f} {m('max'):7.1f} {m('hitches'):8.0f} {m('hitch-ms-per-s'):11.1f} {m('main-busy-ms-per-s'):15.1f}")
EOF
