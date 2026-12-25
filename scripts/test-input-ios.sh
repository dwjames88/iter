#!/bin/bash
# The real-input rig on the iPhone simulator (TESTING-INPUT.md): XCUITest taps, types and drags in the app on the rig's own simulator device,
# headless (no Simulator.app, nothing on the owner's screen), always on the Iter-iOS app (com.dwjames.iter.ios) with the in-memory, sample-data
# switches from Tests/Input/Shared/InputApp.swift. A hold of the lane, kind `sim`: one script, one heavy command, release in the caller's trap.
#
#   scripts/test-input-ios.sh build                 xcodegen + `xcodebuild build-for-testing` of the scheme "Iter iOS Input" into
#                                                   build/DerivedData-input-ios, and the probe dylib. A hold by itself (cold: a long one).
#   scripts/test-input-ios.sh test [CLASS[/TEST]]   test-without-building: InputGuardTests and InputFlowsiOS by default; pictures, trees and logs
#                                                   exported to build/input/ios/<run>/. One xcodebuild, at most 15 minutes.
#   scripts/test-input-ios.sh probe                 only the probe dylib (a clang run, seconds; no Xcode build, no simulator)
#   scripts/test-input-ios.sh stalls [RUNS] [TEST...]  the five stall flows (InputStallsiOS), RUNS each (default 5), probe at ITER_STALL_THRESHOLD_MS (100); prints the stall report
#   scripts/test-input-ios.sh perf [RUNS]           the performance flow, RUNS (default 5) fresh launches in one xcodebuild, with the probe
#                                                   injected into the app under test: console file, first-frame lines, main-thread stalls.
#   scripts/test-input-ios.sh --verdict LOG         judges an xcodebuild test log: prints the verdict line, exits 0 only on PASS.
# Env: ITER_IOS_UDID (default: the "Iter Rebuild" device on iOS 27.2, as scripts/test-ios.sh picks it; iOS 27.0 is refused), ITER_JOBS (default 2),
# ITER_INPUT_DERIVED (derived data; must lie inside this repository's build/), ITER_INPUT_TIMEOUT (seconds for the test run, default 900),
# ITER_INPUT_CONFIG (Debug, the default, or Release: a Release build is made with ITER_RIG_FLAGS=ITER_RIG, as scripts/render.sh does, so the rig's
# launch switches and its first-frame line are compiled in; use a derived-data folder of its own, e.g. build/DerivedData-input-ios-release),
# ITER_INPUT_RECORD=1 (a screen recording of the whole test run, screen.mov, by `simctl io recordVideo`, stopped by its own pid; the iOS 27.2 device has two
# displays and needs ITER_INPUT_RECORD_DISPLAY=1, the one XCUIScreen shows),
# ITER_INPUT_SYSLOG=1 (a second unified-log stream, systemlog.txt: SpringBoard and backboardd lines about gestures, lock, notifications and Home).
# EXIT STATUS: 0 only on a PASS read from the log: the run's own summary line "Executed N tests, with 0 failures" with N above zero, no
# "** TEST FAILED **", and the xcodebuild status 0. The last line is the script's verdict, "test-input-ios: PASS, N tests" or "test-input-ios: FAIL, <why>".
# Never launches the real Mac app, never touches ~/Library/Application Support/Iter, never opens Simulator.app, never kills by name (it stops
# only the `log stream` it started, by its recorded pid). One simulator at a time: another one up exits 2 before anything is booted or built.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac
DERIVED="${ITER_INPUT_DERIVED:-$ROOT/build/DerivedData-input-ios}"
[[ "$DERIVED" == /* ]] || DERIVED="$ROOT/$DERIVED"
case "$DERIVED" in "$ROOT"/build/?*) ;; *) echo "ITER_INPUT_DERIVED must lie inside $ROOT/build/ (got: $DERIVED)" >&2; exit 2 ;; esac
OUTROOT="$ROOT/build/input/ios"
PROBE="$ROOT/build/input/probe/libIterInputProbe.dylib"
SCHEME="Iter iOS Input"
CONFIG="${ITER_INPUT_CONFIG:-Debug}"; case "$CONFIG" in Debug|Release) ;; *) echo "ITER_INPUT_CONFIG must be Debug or Release (got: $CONFIG)" >&2; exit 2 ;; esac
CONFIG_ARGS=(-configuration "$CONFIG"); [ "$CONFIG" = Release ] && CONFIG_ARGS+=(ITER_RIG_FLAGS=ITER_RIG)
BUNDLE_ID="com.dwjames.iter.ios"
TOOLS="$ROOT/Tests/Input/Tools"

# verdict LOG [XCODEBUILD_STATUS]: one line. A pass is never inferred from the absence of an error.
input_verdict() {
  local log="$1" rc="${2:-0}" why=() exe n=0 f=0 suc fail
  if [ ! -s "$log" ]; then echo "test-input-ios: FAIL, the log is missing or empty ($log)"; return 1; fi
  exe="$(grep -aE "Executed [0-9]+ tests?, with [0-9]+ failures?" "$log" | tail -1 || true)"
  if [ -n "$exe" ]; then
    n="$(printf '%s' "$exe" | sed -E 's/.*Executed ([0-9]+) tests?, with ([0-9]+) failures?.*/\1/')"
    f="$(printf '%s' "$exe" | sed -E 's/.*Executed ([0-9]+) tests?, with ([0-9]+) failures?.*/\2/')"
  fi
  suc="$(grep -aEc "\*\* TEST (EXECUTE )?SUCCEEDED \*\*" "$log" || true)"; fail="$(grep -aEc "\*\* TEST (EXECUTE )?FAILED \*\*" "$log" || true)"
  if [ "$rc" -eq 124 ]; then why+=("the run overstayed its cap and was ended (status 124: Tests/Input/Tools/capped_run.py)")
  elif [ "$rc" -ne 0 ]; then why+=("xcodebuild exited with status $rc"); fi
  [ "$fail" -gt 0 ] && why+=("the log says ** TEST FAILED ** (or EXECUTE FAILED)")
  [ "$f" -gt 0 ] && why+=("$f test failures")
  [ -z "$exe" ] && why+=("no \"Executed N tests\" line in the log")
  [ -n "$exe" ] && [ "$n" -eq 0 ] && why+=("no test ran")
  [ "$suc" -eq 0 ] && why+=("no ** TEST SUCCEEDED ** (or EXECUTE SUCCEEDED) line")
  if [ "${#why[@]}" -eq 0 ]; then echo "test-input-ios: PASS, $n tests"; return 0; fi
  local msg="" w; for w in "${why[@]}"; do msg="${msg:+$msg; }$w"; done
  echo "test-input-ios: FAIL, $msg ($exe; log: $log)"; return 1
}
if [ "${1:-}" = "--verdict" ]; then input_verdict "${2:?--verdict needs a log path}" "${3:-0}"; exit $?; fi

MODE="${1:-}"; shift || true
case "$MODE" in build|probe|test|perf|stalls) ;; *) echo "usage: $0 build | probe | test [CLASS[/TEST]] | perf [RUNS] | stalls [RUNS] [testStallsFlow1 ...] | --verdict LOG" >&2; exit 2 ;; esac

# The device: the one scripts/test-ios.sh picks (the rig's own, "Iter Rebuild" on iOS 27.2), refused on the iOS 27.0 runtime.
UDID="${ITER_IOS_UDID:-$("$ROOT/scripts/test-ios.sh" --print-device | awk '/^udid:/{print $2}')}"
UDID="$(printf '%s' "$UDID" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
[ -n "$UDID" ] || { echo "No simulator to use (ITER_IOS_UDID blank, or no device found)" >&2; exit 2; }
if xcrun simctl list devices -j | python3 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    if any(d["udid"]==sys.argv[1] for d in ds) and "iOS-27-0" in rid: sys.exit(0)
sys.exit(1)' "$UDID"; then echo "Refusing $UDID: iOS 27.0 runtime" >&2; exit 1; fi
. "$ROOT/scripts/rig-sim.sh"
rig_one_device_guard "$UDID" || exit $?
DEST="platform=iOS Simulator,id=$UDID"

build_probe() {
  mkdir -p "$ROOT/build/input/probe"
  echo "== probe (Tests/Input/Probe/InputProbe.c, for the iOS Simulator)"
  if xcrun --sdk iphonesimulator clang -arch arm64 -mios-simulator-version-min=26.0 -dynamiclib -O1 -Wall -o "$PROBE" "$ROOT/Tests/Input/Probe/InputProbe.c" -install_name @rpath/libIterInputProbe.dylib 2>"$ROOT/build/input/probe/clang.log" \
     && codesign -f -s - "$PROBE" 2>>"$ROOT/build/input/probe/clang.log"; then echo "probe: built $PROBE"; return 0
  else echo "probe: NOT built (perf runs will have no console file or stall log); see $ROOT/build/input/probe/clang.log"; head -20 "$ROOT/build/input/probe/clang.log"; rm -f "$PROBE"; return 1; fi
}
if [ "$MODE" = probe ]; then build_probe && { echo "test-input-ios: PROBE OK"; exit 0; } || { echo "test-input-ios: FAIL, the probe did not build"; exit 1; }; fi
if [ "$MODE" = build ]; then
  build_probe
  command -v xcodegen >/dev/null || { echo "test-input-ios: FAIL, XcodeGen is needed (brew install xcodegen)"; exit 1; }
  echo "== xcodegen"
  xcodegen generate --quiet || { echo "test-input-ios: FAIL, xcodegen failed"; exit 1; }
  echo "== xcodebuild build-for-testing ($SCHEME, $CONFIG, $UDID) at $(date -u +%H:%M:%SZ)"
  BLOG="$ROOT/build/input/build-ios-$CONFIG.log"; mkdir -p "$ROOT/build/input"
  python3 -I "$TOOLS/capped_run.py" "${ITER_INPUT_BUILD_TIMEOUT:-840}" -- xcodebuild build-for-testing -project Iter.xcodeproj -scheme "$SCHEME" "${CONFIG_ARGS[@]}" -destination "$DEST" -derivedDataPath "$DERIVED" -jobs "$JOBS" > "$BLOG" 2>&1
  rc=$?
  grep -aE "error:|\*\* TEST BUILD (SUCCEEDED|FAILED) \*\*" "$BLOG" | sort -u | head -30
  echo "build ended $(date -u +%H:%M:%SZ), xcodebuild status $rc, log $BLOG"
  if [ $rc -eq 0 ] && grep -aq "\*\* TEST BUILD SUCCEEDED \*\*" "$BLOG"; then echo "test-input-ios: BUILD OK"; exit 0; fi
  echo "test-input-ios: FAIL, the build failed (xcodebuild status $rc; log: $BLOG)"; exit 1
fi

# ---- test and perf ----
[ -d "$DERIVED/Build/Products" ] || { echo "test-input-ios: FAIL, no build at $DERIVED (run: $0 build)"; exit 1; }
RUN="$(date -u +%Y%m%dT%H%M%SZ)-$MODE"
DIR="$OUTROOT/$RUN"; mkdir -p "$DIR"
LOG="$DIR/xcodebuild.log"
ONLY=()
if [ "$MODE" = test ]; then
  if [ $# -gt 0 ]; then for t in "$@"; do ONLY+=(-only-testing:"IterInputTestsiOS/$t"); done
  else ONLY=(-only-testing:IterInputTestsiOS/InputGuardTests -only-testing:IterInputTestsiOS/InputFlowsiOS); fi
elif [ "$MODE" = stalls ]; then
  # The five stall flows (Tests/Input/iOS/InputStallsiOS.swift) under the probe at ITER_STALL_THRESHOLD_MS (default 100): N runs each, every step stamped, then the report.
  RUNS="${1:-5}"; [ $# -gt 0 ] && shift
  if [ $# -gt 0 ]; then for t in "$@"; do ONLY+=(-only-testing:"IterInputTestsiOS/InputStallsiOS/$t"); done; else ONLY=(-only-testing:IterInputTestsiOS/InputStallsiOS); fi
  mkdir -p "$DIR/stalls"
  export TEST_RUNNER_ITER_STALL_RUNS="$RUNS" TEST_RUNNER_ITER_STALL_DIR="$DIR/stalls" TEST_RUNNER_ITER_STALL_THRESHOLD="${ITER_STALL_THRESHOLD_MS:-100}"
  if [ -f "$PROBE" ]; then export TEST_RUNNER_ITER_PROBE_DYLIB="$PROBE"; else echo "(no probe dylib: the flows run unwatched and there will be no stall report)"; fi
else
  RUNS="${1:-5}"
  ONLY=(-only-testing:IterInputTestsiOS/InputPerfiOS/testPerformanceFlow)
  mkdir -p "$DIR/perf"
  export TEST_RUNNER_ITER_PERF_RUNS="$RUNS" TEST_RUNNER_ITER_PERF_DIR="$DIR/perf"
  if [ -f "$PROBE" ]; then export TEST_RUNNER_ITER_PROBE_DYLIB="$PROBE"; else echo "(no probe dylib: the runs have no console file or stall log)"; fi
fi
# ITER_INPUT_ITERATIONS=N: run the selected tests N times in the one xcodebuild (`-test-iterations N`), each iteration with its own launch; for a flaky route, to count misses.
ITERS=()
[ "${ITER_INPUT_ITERATIONS:-1}" -gt 1 ] 2>/dev/null && ITERS=(-test-iterations "$ITER_INPUT_ITERATIONS")   # xcodebuild refuses -test-iterations 1
sim_lock_guard
STATE="$(xcrun simctl list devices | grep "$UDID" | sed -E 's/.*\((Booted|Shutdown|[A-Za-z ]+)\) *$/\1/')"
if [ "$STATE" != "Booted" ]; then xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" >/dev/null; fi
# The app's unified log for the run (its own pid is recorded; it is stopped by that pid only).
xcrun simctl spawn "$UDID" log stream --predicate 'process == "Iter"' --level debug --style compact > "$DIR/applog.txt" 2>&1 &
LOGPID=$!
SYSPID=""; RECPID=""
if [ "${ITER_INPUT_SYSLOG:-0}" = 1 ]; then
  xcrun simctl spawn "$UDID" log stream --level debug --style compact --predicate '(process == "SpringBoard" OR process == "backboardd") AND (eventMessage CONTAINS[c] "gesture" OR eventMessage CONTAINS[c] "notification center" OR eventMessage CONTAINS[c] "coversheet" OR eventMessage CONTAINS[c] "lock screen" OR eventMessage CONTAINS[c] "lockscreen" OR eventMessage CONTAINS[c] "home" OR eventMessage CONTAINS[c] "edge" OR eventMessage CONTAINS[c] "backlight" OR eventMessage CONTAINS[c] "idle")' > "$DIR/systemlog.txt" 2>&1 &
  SYSPID=$!
fi
if [ "${ITER_INPUT_RECORD:-0}" = 1 ]; then
  xcrun simctl io "$UDID" recordVideo ${ITER_INPUT_RECORD_DISPLAY:+--display=$ITER_INPUT_RECORD_DISPLAY} --codec h264 --force "$DIR/screen.mov" > "$DIR/record.txt" 2>&1 &
  RECPID=$!
  echo "recording started: pid $RECPID at $(python3 -c 'import time; print("%.3f" % time.time())') (epoch seconds)"
fi
echo "== xcodebuild test-without-building ($MODE, $UDID) at $(date -u +%H:%M:%SZ); log $LOG"
python3 -I "$TOOLS/capped_run.py" "${ITER_INPUT_TIMEOUT:-900}" -- xcodebuild test-without-building -project Iter.xcodeproj -scheme "$SCHEME" "${CONFIG_ARGS[@]}" -destination "$DEST" -derivedDataPath "$DERIVED" \
  -resultBundlePath "$DIR/result.xcresult" "${ONLY[@]}" ${ITERS[@]+"${ITERS[@]}"} > "$LOG" 2>&1
RC=$?
echo "test run ended $(date -u +%H:%M:%SZ), xcodebuild status $RC"
if ps -o command= -p "$LOGPID" 2>/dev/null | grep -q "log stream"; then kill "$LOGPID" 2>/dev/null; fi
wait "$LOGPID" 2>/dev/null
if [ -n "$SYSPID" ]; then if ps -o command= -p "$SYSPID" 2>/dev/null | grep -q "log stream"; then kill "$SYSPID" 2>/dev/null; fi; wait "$SYSPID" 2>/dev/null; fi
if [ -n "$RECPID" ]; then   # SIGINT finalises the movie file; only the pid started above, and only while it is still that command
  if ps -o command= -p "$RECPID" 2>/dev/null | grep -q "recordVideo"; then kill -INT "$RECPID" 2>/dev/null; fi
  wait "$RECPID" 2>/dev/null
  ls -l "$DIR/screen.mov" 2>/dev/null
fi
if ps -axo command= | grep -q "^/Applications/Simulator.app/"; then echo "NOTE: Simulator.app is running (not started by this script)"; fi

echo "== results"
grep -aE "^Test Case '.*' (passed|failed)" "$LOG" | sed -E "s/^Test Case '(.*)' (passed|failed) \((.*) seconds\)\./  \2  \1  (\3 s)/" 
grep -aE "error: " "$LOG" | sed -E 's/^.*\/Tests\/Input\//    Tests\/Input\//' | cut -c1-300 | sort -u | head -30
grep -aE "^INPUT" "$LOG" | cut -c1-240 | head -80
if [ -d "$DIR/result.xcresult" ]; then
  echo "== pictures and text exported to $DIR"
  python3 "$TOOLS/export_attachments.py" "$DIR/result.xcresult" "$DIR" 2>&1 | tail -80
fi
if [ "$MODE" = perf ]; then
  echo "== performance"
  python3 "$TOOLS/summarize_perf.py" "$DIR/perf" 2>&1 | sed '/^Main-thread stalls over the threshold/,$d'
  python3 "$TOOLS/analyze_stalls.py" "$DIR/perf" 2>&1
fi
if [ "$MODE" = stalls ]; then
  echo "== stall report"
  DSYM="$DERIVED/Build/Products/$CONFIG-iphonesimulator/Iter.app.dSYM/Contents/Resources/DWARF/Iter"
  if [ -f "$DSYM" ]; then python3 -I "$TOOLS/stall_report.py" "$DIR/stalls" --dsym "$DSYM" --repo "$ROOT" --threshold-ms "${ITER_STALL_THRESHOLD_MS:-100}" > "$DIR/stall-report.txt" 2>&1; cut -c1-400 "$DIR/stall-report.txt" | head -150
  else echo "(no dSYM at $DSYM: no report; the raw files are in $DIR/stalls)"; fi
fi
input_verdict "$LOG" "$RC"
