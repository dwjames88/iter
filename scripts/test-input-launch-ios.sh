#!/bin/bash
# The app ALONE on the iPhone simulator (TESTING-INPUT.md, "The app alone"): plain `xcrun simctl launch` of the Iter-iOS app, with no XCUITest, no
# test runner and so no accessibility bundle loaded by a UI test; what a person waits for. A hold of the lane, kind `sim`: one script, release in the
# caller's own EXIT trap. It does NOT build: the app is the one `scripts/test-input-ios.sh build` made (Release: ITER_INPUT_CONFIG=Release
# ITER_INPUT_DERIVED=build/DerivedData-input-ios-release).
#
#   scripts/test-input-launch-ios.sh --udid UDID [--config Release|Debug] [--plan PHASE:SCENARIO:N,...] [--settle SECONDS] [--display N] [--label NAME]
#
#   --plan   what to do, in order, on ONE boot of the device (default plain:montana:5):
#              plain:SCENARIO:N    N launches with the app's console in a file and nothing else injected: the numbers a person waits for.
#              probe:SCENARIO:N    N launches with the stall probe (Tests/Input/Probe) injected by SIMCTL_CHILD_DYLD_INSERT_LIBRARIES: a console file
#                                  and a stall log with stack samples (the probe's own watchdog costs a little, so these are not the timing numbers).
#              record:SCENARIO:N   N launches while `simctl io recordVideo` records the screen (rec-*.mov, with the epoch of the recording's start and
#                                  of the launch call in rec-*.times): what is on screen while the app starts.
#              early:SCENARIO:N    like probe, but the probe's watchdog starts at once (ITER_PROBE_START_MS=0) with a 100 ms threshold (ITER_LAUNCH_THRESHOLD_MS=50 for 50 ms): the launch itself is
#                                  sampled every 50 ms from about 350 ms after exec (when the probe loads) to the first run-loop turn and beyond.
#            SCENARIO is montana (the Montana Loop at Home, Home's sheet at its default detent) or montana-trip (the same world with -IterPanel trip
#            -IterSheetDetent large: the trip's first Day view is built during the launch).
#   --settle seconds to wait after the device has booted and the app is installed (default 20): the first minute of a boot is busy with the
#            system's own start-up, and a launch in it is slower for reasons that are not the app's.
#   --check  runs the guards only (bundle id, switches, plan, one-device) and exits: nothing is booted or launched.
#   --display  the display number for `simctl io recordVideo` (the iPhone Duo on iOS 27.2 needs 1; the iPhone 17 Pro needs none).
#
# Safety (the same as the XCUITest rig, Tests/Input/Shared/InputApp.swift): the bundle id is fixed to com.dwjames.iter.ios and read back from the
# built app's Info.plist (anything else exits 2); every launch carries `-IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES`, a sample
# seed, a fixed clock and location; never a store path; the switches are compared with InputApp.swift's own at the start. The device is the one
# you name, never the Mac's real app, never ~/Library/Application Support/Iter. One simulator at a time (scripts/rig-sim.sh). Nothing is changed in
# the simulator's settings; the device is shut down at the end.
# The last line is `test-input-launch: PASS, ...` or `FAIL, <why>`; a pass is every plain launch having printed its content-ready line.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2
BUNDLE_ID="com.dwjames.iter.ios"
CONFIG=Release; UDID=""; PLAN="plain:montana:5"; SETTLE=20; DISPLAY_ARG=""; LABEL=""; CHECK=0
usage() { echo "usage: $0 --udid UDID [--config Release|Debug] [--plan plain:montana:5,probe:montana:5,record:montana:2] [--settle SECONDS] [--display N] [--label NAME]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --udid) UDID="$(printf '%s' "${2:-}" | tr '[:lower:]' '[:upper:]')"; shift 2 ;;
    --config) CONFIG="${2:-}"; shift 2 ;;
    --plan) PLAN="${2:-}"; shift 2 ;;
    --settle) SETTLE="${2:-}"; shift 2 ;;
    --display) DISPLAY_ARG="${2:-}"; shift 2 ;;
    --label) LABEL="${2:-}"; shift 2 ;;
    --check) CHECK=1; shift ;;
    *) usage ;;
  esac
done
[ -n "$UDID" ] || usage
case "$CONFIG" in Release) APP="$ROOT/build/DerivedData-input-ios-release/Build/Products/Release-iphonesimulator/Iter.app" ;;
                  Debug) APP="$ROOT/build/DerivedData-input-ios/Build/Products/Debug-iphonesimulator/Iter.app" ;; *) usage ;; esac
case "$SETTLE" in ''|*[!0-9]*) usage ;; esac
PROBE="$ROOT/build/input/probe/libIterInputProbe.dylib"

# ---- the guard ----
[ -d "$APP" ] || { echo "test-input-launch: FAIL, no built app at $APP (run scripts/test-input-ios.sh build first)"; exit 1; }
PLIST_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist" 2>/dev/null)"
if [ "$PLIST_ID" != "$BUNDLE_ID" ]; then echo "test-input-launch: REFUSED, the app at $APP has bundle id '$PLIST_ID', not $BUNDLE_ID" >&2; exit 2; fi
if [ "$BUNDLE_ID" = "com.dwjames.iter" ]; then echo "test-input-launch: REFUSED, that is the real Mac app" >&2; exit 2; fi
BASE_ARGS=(-IterShell new -IterInMemoryStore YES -IterSampleDataEnabled YES -IterClock 12)
MONTANA_ARGS=(-IterSeedTrip montana -IterNow 2027-06-12T07:30:00-06:00 -IterLocation 48.41,-114.34)
# The same switches as InputApp.swift, read from it: a drift between the two would make this script measure another world.
SWIFT="$ROOT/Tests/Input/Shared/InputApp.swift"
grep -qF '["-IterShell", "new", "-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterClock", "12"]' "$SWIFT" \
  && grep -qF 'case .montana: ["-IterSeedTrip", "montana", "-IterNow", "2027-06-12T07:30:00-06:00", "-IterLocation", "48.41,-114.34"]' "$SWIFT" \
  || { echo "test-input-launch: REFUSED, the launch switches here differ from Tests/Input/Shared/InputApp.swift" >&2; exit 2; }
scenario_args() {   # prints the arguments of a scenario, one per line
  case "$1" in
    montana) printf '%s\n' "${BASE_ARGS[@]}" "${MONTANA_ARGS[@]}" ;;
    montana-trip) printf '%s\n' "${BASE_ARGS[@]}" "${MONTANA_ARGS[@]}" -IterPanel trip -IterSheetDetent large ;;
    *) return 1 ;;
  esac
}
for entry in $(echo "$PLAN" | tr ',' ' '); do
  phase="${entry%%:*}"; rest="${entry#*:}"; scen="${rest%%:*}"; n="${rest#*:}"
  case "$phase" in plain|probe|early|record) ;; *) echo "test-input-launch: bad plan entry '$entry'" >&2; usage ;; esac
  scenario_args "$scen" >/dev/null || { echo "test-input-launch: unknown scenario '$scen' in '$entry'" >&2; usage; }
  case "$n" in ''|*[!0-9]*) usage ;; esac
  if { [ "$phase" = probe ] || [ "$phase" = early ]; } && [ ! -f "$PROBE" ]; then echo "test-input-launch: FAIL, no probe dylib at $PROBE (scripts/test-input-ios.sh probe)"; exit 1; fi
done
if xcrun simctl list devices -j | python3 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    if any(d["udid"]==sys.argv[1] for d in ds) and "iOS-27-0" in rid: sys.exit(0)
sys.exit(1)' "$UDID"; then echo "test-input-launch: REFUSED $UDID: iOS 27.0 runtime" >&2; exit 2; fi
. "$ROOT/scripts/rig-sim.sh"
rig_one_device_guard "$UDID" || exit $?
if [ "$CHECK" = 1 ]; then echo "test-input-launch: guards OK (app $PLIST_ID at $APP; plan $PLAN; nothing booted, nothing launched)"; exit 0; fi

RUN="$(date -u +%Y%m%dT%H%M%SZ)-launch${LABEL:+-$LABEL}"
DIR="$ROOT/build/input/ios/$RUN"; mkdir -p "$DIR"
ROWS="$DIR/launch-rows.txt"; : > "$ROWS"
epoch() { python3 -c 'import time; print("%.3f" % time.time())'; }
dev_name() { xcrun simctl list devices -j | python3 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["name"], "(" + rid.split(".")[-1] + ")")' "$1"; }
ms_of() { grep -ah "iter-launch: $2 ms=" "$1" 2>/dev/null | head -1 | sed -E 's/.*ms=([0-9]+).*/\1/'; }
wait_for_line() {   # FILE PATTERN SECONDS: polls every 0.2 s
  local f="$1" pat="$2" i=0 max=$(( $3 * 5 ))
  while [ $i -lt $max ]; do grep -aq "$pat" "$f" 2>/dev/null && return 0; sleep 0.2; i=$((i + 1)); done
  return 1
}
bounded() {   # SECONDS CMD...: runs CMD, stops it (only this pid, after checking it is a simctl) when it takes longer
  local secs="$1" pid i=0; shift
  "$@" & pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.5; i=$((i + 1))
    if [ $i -ge $((secs * 2)) ]; then
      if ps -o command= -p "$pid" 2>/dev/null | grep -q "simctl"; then kill "$pid" 2>/dev/null; fi
      wait "$pid" 2>/dev/null; return 124
    fi
  done
  wait "$pid"
}

echo "== test-input-launch: $(dev_name "$UDID") $UDID, $CONFIG app $APP"
echo "   plan: $PLAN; settle ${SETTLE}s; at $(date -u +%H:%M:%SZ); output $DIR"
echo "   machine before: $(uptime | sed -E 's/.*(load averages?: .*)/\1/'); $(memory_pressure | tail -1)"
sim_lock_guard
xcrun simctl shutdown all >/dev/null 2>&1
BOOT_T0="$(epoch)"
xcrun simctl boot "$UDID" || { echo "test-input-launch: FAIL, the device did not boot"; exit 1; }
bounded 240 xcrun simctl bootstatus "$UDID" > "$DIR/bootstatus.txt" 2>&1 || { echo "test-input-launch: FAIL, boot status did not finish in 240 s (see $DIR/bootstatus.txt)"; exit 1; }
BOOT_T1="$(epoch)"
xcrun simctl install "$UDID" "$APP" || { echo "test-input-launch: FAIL, the install failed"; exit 1; }
echo "   booted in $(python3 -c "print('%.1f' % ($BOOT_T1 - $BOOT_T0))") s; installed; settling ${SETTLE}s"
sleep "$SETTLE"
echo "   machine at the first launch: $(uptime | sed -E 's/.*(load averages?: .*)/\1/'); $(memory_pressure | tail -1)"

PLAIN_TOTAL=0; PLAIN_OK=0; BAD=""
for entry in $(echo "$PLAN" | tr ',' ' '); do
  phase="${entry%%:*}"; rest="${entry#*:}"; scen="${rest%%:*}"; n="${rest#*:}"
  ARGS=(); while IFS= read -r a; do ARGS+=("$a"); done < <(scenario_args "$scen")
  for run in $(seq 1 "$n"); do
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
    sleep 3
    ENVV=(); OUT="$DIR/plain-$scen-run$run.out"; ERR="$DIR/plain-$scen-run$run.err"; READY_FILE="$OUT"
    REC_PID=""; REC_T=""
    case "$phase" in
      probe|early)
        TAG="$scen"; EXTRA_ENV=()
        if [ "$phase" = early ]; then TAG="$scen-early"; EXTRA_ENV=("SIMCTL_CHILD_ITER_PROBE_START_MS=0" "SIMCTL_CHILD_ITER_STALL_THRESHOLD_MS=${ITER_LAUNCH_THRESHOLD_MS:-100}"); fi
        rm -f "$DIR/stalls-run$run-$TAG.txt" "$DIR/console-run$run-$TAG.txt"
        ENVV=("SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=$PROBE" "SIMCTL_CHILD_ITER_CONSOLE_LOG=$DIR/console-run$run-$TAG.txt" "SIMCTL_CHILD_ITER_STALL_LOG=$DIR/stalls-run$run-$TAG.txt" "${EXTRA_ENV[@]}")
        READY_FILE="$DIR/console-run$run-$TAG.txt"; OUT=""; ERR="" ;;
      record)
        OUT="$DIR/rec-$scen-run$run.out"; ERR="$DIR/rec-$scen-run$run.err"; READY_FILE="$OUT"
        xcrun simctl io "$UDID" recordVideo ${DISPLAY_ARG:+--display=$DISPLAY_ARG} --codec h264 --force "$DIR/rec-$scen-run$run.mov" > "$DIR/rec-$scen-run$run.log" 2>&1 &
        REC_PID=$!; REC_T="$(epoch)"; sleep 2 ;;
    esac
    CALL="$(epoch)"
    if [ "$phase" = probe ] || [ "$phase" = early ]; then
      env "${ENVV[@]}" xcrun simctl launch "$UDID" "$BUNDLE_ID" "${ARGS[@]}" > "$DIR/launch-$phase-$scen-run$run.txt" 2>&1
    else
      xcrun simctl launch --stdout="$OUT" --stderr="$ERR" "$UDID" "$BUNDLE_ID" "${ARGS[@]}" > "$DIR/launch-$phase-$scen-run$run.txt" 2>&1
    fi
    RETURNED="$(epoch)"
    PID="$(sed -E -n 's/^[^:]+: ([0-9]+)$/\1/p' "$DIR/launch-$phase-$scen-run$run.txt" | head -1)"
    if wait_for_line "$READY_FILE" "iter-launch: content-ready" 60; then READY=ok; else READY=MISSING; fi
    SEEN="$(epoch)"
    if [ "$phase" = record ]; then
      sleep 3
      if [ -n "$REC_PID" ] && ps -o command= -p "$REC_PID" 2>/dev/null | grep -q "recordVideo"; then kill -INT "$REC_PID" 2>/dev/null; fi
      wait "$REC_PID" 2>/dev/null
      echo "recording-started-epoch=$REC_T launch-call-epoch=$CALL launch-returned-epoch=$RETURNED display=${DISPLAY_ARG:-default}" > "$DIR/rec-$scen-run$run.times"
    fi
    sleep 2   # the probe's last lines and the app's last output
    WA="$(ms_of "$READY_FILE" window-appeared)"; FF="$(ms_of "$READY_FILE" first-frame)"; CR="$(ms_of "$READY_FILE" content-ready)"
    DETAIL="$(grep -ah "iter-launch: content-ready" "$READY_FILE" 2>/dev/null | head -1 | sed -E 's/.*t=[0-9.]+ ?//')"
    echo "LAUNCH phase=$phase scenario=$scen run=$run pid=${PID:-?} call=$CALL returned=$RETURNED seen=$SEEN window-appeared=${WA:--} first-frame=${FF:--} content-ready=${CR:--} ready=$READY detail=\"$DETAIL\"" | tee -a "$ROWS"
    if [ "$phase" = plain ]; then PLAIN_TOTAL=$((PLAIN_TOTAL + 1)); [ "$READY" = ok ] && [ -n "$FF" ] && PLAIN_OK=$((PLAIN_OK + 1)); fi
    [ "$READY" = ok ] || BAD="$BAD $phase:$scen:run$run"
  done
done
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
echo "   machine after: $(uptime | sed -E 's/.*(load averages?: .*)/\1/'); $(memory_pressure | tail -1)"
xcrun simctl shutdown "$UDID" >/dev/null 2>&1
echo "   ended $(date -u +%H:%M:%SZ)"
if [ -z "$BAD" ] && [ "$PLAIN_TOTAL" -gt 0 ] && [ "$PLAIN_OK" -eq "$PLAIN_TOTAL" ]; then echo "test-input-launch: PASS, $PLAIN_OK of $PLAIN_TOTAL plain launches printed first-frame and content-ready ($ROWS)"; exit 0; fi
if [ -z "$BAD" ] && [ "$PLAIN_TOTAL" -eq 0 ]; then echo "test-input-launch: PASS, no plain launches in the plan; every launch printed content-ready ($ROWS)"; exit 0; fi
echo "test-input-launch: FAIL, launches without a content-ready line:${BAD:- none}; plain launches complete: $PLAIN_OK of $PLAIN_TOTAL ($ROWS)"; exit 1
