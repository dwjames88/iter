#!/bin/bash
# The real-input rig on the Mac (TESTING-INPUT.md). XCUITest on the Mac is NOT run by this script: it takes over the owner's pointer and keyboard and needs
# Automation Mode (a system setting and his password). This script drives the Mac RENDER COPY's window, which the app keeps BELOW the desktop
# (-IterRenderWindow behind), through the Accessibility API (Tests/Input/Mac/ax.py, flows_mac.py): AXPress on the real controls and key events posted to the
# render copy's pid. The Accessibility permission is already held by the app that hosts our shells (AXIsProcessTrusted() is true there).
#
#   scripts/test-input-mac.sh build     builds the render copy (scripts/render.sh, Debug). A hold by itself.
#   scripts/test-input-mac.sh flows     flows 1 and 2, each against its OWN freshly launched render copy; pictures and trees to build/input/mac/<run>/.
#
# `flows` REFUSES to start (exit 4) while the Mac's screen is locked, and it takes keyboard focus for the seconds of each key flow (the previous front app is put
# back at the end). It was written without being run on the Mac (WAVE 0: the screen was locked and the owner away): the first real run is the lead's call.
# It never launches the real app (com.dwjames.iter): it reads the bundle id of the app it is about to open and refuses anything but the render id. It stops only the pid it
# started (the one new process of this worktree's own binary path, and only after checking its command line), never matches or signals any other instance,
# and passes -IterSmokeQuitAfter so an abandoned copy quits by itself.
# EXIT STATUS: 0 only on "test-input-mac: PASS, N checks in 2 flows" (read from the flows' own summary lines); 1 any failed check or a flow that could not start;
# 4 the screen is locked, or Accessibility is not allowed for this process (nothing was launched).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
RENDER_ID="com.dwjames.iter.render"
APP="$ROOT/build/render/Iter.app"
BIN="$APP/Contents/MacOS/Iter"
FLOWS="$ROOT/Tests/Input/Mac/flows_mac.py"
MODE="${1:-}"
case "$MODE" in build|flows) ;; *) echo "usage: $0 build | flows" >&2; exit 2 ;; esac

if [ "$MODE" = build ]; then
  mkdir -p "$ROOT/build/input"
  echo "== render copy (scripts/render.sh) at $(date -u +%H:%M:%SZ)"
  ITER_JOBS="${ITER_JOBS:-2}" "$ROOT/scripts/render.sh" > "$ROOT/build/input/render-build.log" 2>&1
  rc=$?
  tail -5 "$ROOT/build/input/render-build.log" | cut -c1-240
  [ $rc -eq 0 ] && [ -x "$BIN" ] && { echo "test-input-mac: BUILD OK"; exit 0; }
  echo "test-input-mac: FAIL, the render copy did not build (status $rc; log: $ROOT/build/input/render-build.log)"; exit 1
fi

# ---- flows ----
[ -x "$BIN" ] || { echo "test-input-mac: FAIL, no render copy at $APP (run: $0 build)"; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
[ "$ID" = "$RENDER_ID" ] || { echo "Refusing to launch: bundle id is '$ID', not $RENDER_ID" >&2; exit 1; }
if [ "$(ioreg -n Root -d1 2>/dev/null | grep -c '"CGSSessionScreenIsLocked"=Yes')" -gt 0 ]; then
  echo "test-input-mac: STOPPED, the Mac's screen is locked (CGSSessionScreenIsLocked): the Accessibility route needs it unlocked, and unlocking is the owner's. Nothing was launched."; exit 4
fi
if ! /usr/bin/python3 -I -c '
import ctypes, sys
ax = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
ax.AXIsProcessTrusted.restype = ctypes.c_bool
sys.exit(0 if ax.AXIsProcessTrusted() else 1)'; then
  echo "test-input-mac: STOPPED, AXIsProcessTrusted() is false for python3 under this shell (parent chain: $(ps -o comm= -p $PPID)). No prompt was requested; nothing was launched."; exit 4
fi
RUN="$(date -u +%Y%m%dT%H%M%SZ)"; DIR="$ROOT/build/input/mac/$RUN"; mkdir -p "$DIR"
TOTAL=0; FAILED=0; PASSED_CHECKS=0; FLOWS_RUN=0
run_flow() { # FLOW LOCATION
  local flow="$1" location="$2" log="$DIR/$1-app.log" pid="" wid="" ready="" before cmd
  : > "$log"
  before="$(pgrep -f "$BIN" || true)"
  open -g -n --env "TZ=America/Denver" --stdout "$log" --stderr "$log" "$APP" --args \
    -IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES -IterSeedTrip montana -IterNow 2027-06-12T07:30:00-06:00 -IterClock 12 -IterLocation "$location" \
    -IterSmokeQuitAfter 240 -IterRenderWindow behind -IterAppearance light -IterWindowSize 1280x820
  for _ in $(seq 1 50); do
    for p in $(pgrep -f "$BIN" || true); do case " $before " in *" $p "*) ;; *) pid="$p" ;; esac; done
    [ -n "$pid" ] && break
    sleep 0.2
  done
  [ -n "$pid" ] || { echo "$flow: the render copy did not start"; return 1; }
  cmd="$(ps -o command= -p "$pid")"; case "$cmd" in "$BIN"*) ;; *) echo "$flow: pid $pid is not this worktree's render copy ($cmd): refusing"; return 1 ;; esac
  for _ in $(seq 1 600); do
    kill -0 "$pid" 2>/dev/null || { echo "$flow: the render copy exited early; log:"; tail -5 "$log"; return 1; }
    wid="$(sed -n "s/^iter-rig: window id=\([0-9]*\) pid=$pid .*/\1/p" "$log" | head -1)"
    ready="$(grep -m1 '^iter-launch: content-ready' "$log" || true)"
    [ -n "$wid" ] && [ -n "$ready" ] && break
    wid=""; sleep 0.1
  done
  [ -n "$wid" ] || { echo "$flow: no ready window after 60 s; log:"; tail -8 "$log"; cleanup_pid "$pid"; return 1; }
  echo "== $flow: pid $pid, window $wid, $ready"
  sleep 3
  WID="$wid" /usr/bin/python3 -I "$FLOWS" "$pid" "$flow" "$DIR" 2>&1 | tee "$DIR/$flow.out" | grep -a -E "CHECK|test-input-mac:|Traceback|Error|picture|tree kept" | cut -c1-260
  local summary; summary="$(grep -a "^test-input-mac: $flow " "$DIR/$flow.out" | tail -1)"
  cleanup_pid "$pid"
  [ -n "$summary" ] || { echo "$flow: no summary line (the flow did not finish)"; return 1; }
  local counts; counts="$(printf '%s' "$summary" | sed -nE 's/.* ([0-9]+)\/([0-9]+) checks.*/\1 \2/p')"
  PASSED_CHECKS=$((PASSED_CHECKS + ${counts%% *})); TOTAL=$((TOTAL + ${counts##* }))
  case "$summary" in *" PASS "*) return 0 ;; *) return 1 ;; esac
}
cleanup_pid() { local p="$1"; if kill -0 "$p" 2>/dev/null && ps -o command= -p "$p" | grep -q "^$BIN"; then kill "$p" 2>/dev/null; sleep 1; fi; }
run_flow flow1 48.41,-114.34 || FAILED=$((FAILED+1)); FLOWS_RUN=$((FLOWS_RUN+1))
run_flow flow2 38.39,-109.87 || FAILED=$((FAILED+1)); FLOWS_RUN=$((FLOWS_RUN+1))
echo "pictures and trees: $DIR"
if [ "$FAILED" -eq 0 ] && [ "$TOTAL" -gt 0 ]; then echo "test-input-mac: PASS, $PASSED_CHECKS checks in $FLOWS_RUN flows"; exit 0; fi
echo "test-input-mac: FAIL, $FAILED of $FLOWS_RUN flows failed ($PASSED_CHECKS of $TOTAL checks passed; output in $DIR)"; exit 1
