#!/bin/bash
# Builds the iPhone and iPad app and runs its tests on a Simulator, headless (no Simulator.app window).
# Pinned to the iOS 27.2 runtime BY NAME (never "newest": the iOS 27.0 beta runtime crash-loops PosterBoard).
#   scripts/test-ios.sh                         the "Iter Rebuild" device on iOS 27.2 (created, not booted, if missing)
#   ITER_IOS_DEVICE="My Sim" scripts/test-ios.sh
#   ITER_IOS_UDID=<udid> scripts/test-ios.sh    a specific simulator (still refused if it is on iOS 27.0)
#   ITER_IOS_RUNTIME="iOS 26.5" scripts/test-ios.sh   documented fallback if 27.2 misbehaves
#   scripts/test-ios.sh --print-device          print the chosen runtime, name and udid, then stop
#   scripts/test-ios.sh --self-test-cap         shows a run that overstays its cap being ended and judged FAIL (no simulator, no build)
#   scripts/test-ios.sh --verdict LOG [STATUS]  judge an existing xctest log the way a run does (STATUS = the runner's exit status,
#                                               default 0): prints the verdict line, exits 0 only on PASS. Builds and runs nothing.
# EXIT STATUS: 0 only when the tests were actually checked and passed: the runner ended normally (not ended by its cap, not a
# crash), at least one test ran, and neither Swift Testing nor XCTest reported a failure. The last line printed is the script's own
# verdict, "test-ios: PASS, N Swift Testing tests, M XCTest tests" or "test-ios: FAIL, <why> ..."; quote that line, not a grep.
# Also runs the Packages/Iter tests (swift test). It never runs or quits the Mac app and never opens Simulator.app.
# The app-hosted bundle (IterAppTests iOS) is built with `xcodebuild build-for-testing` and run with `simctl spawn ... xctest`:
# `xcodebuild test` hangs before reaching the runner on this Mac. The bundle links Iter.debug.dylib (inside Iter.app) for
# `@testable import Iter`, so spawning xctest with that folder on DYLD_*_PATH is enough; the app is never installed or launched.
#   ITER_SNAPSHOT_RECORD=1 scripts/test-ios.sh       also writes Design/snapshots/rebuild/go/*-ios-*.png
#   ITER_IOS_SKIP_PACKAGE=1 scripts/test-ios.sh      only the app-hosted bundle
#   ITER_IOS_TIMEOUT=900 ITER_IOS_GRACE=15      the runner's cap in seconds and the wait between TERM and KILL (a real cap: Tests/Input/Tools/capped_run.py)
#   ITER_IOS_FILTER="GoPresentationTests" ...        an XCTest filter (Swift Testing always runs the whole bundle)
# One simulator at a time: if any simulator other than this run's own device is up (any state but Shutdown, Shutting Down or Creating), the
# script names each one and exits 2 before it runs the package tests, boots or builds anything (scripts/rig-sim.sh). It shuts nothing down.
# It leaves its own device booted: the caller runs `xcrun simctl shutdown all` after it, before the next simulator script.
# Uses Xcode.app (the iOS 27.2 SDK) unless DEVELOPER_DIR is set; the default xcodebuild on this Mac is a beta with the 27.0 SDK.
set -euo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DERIVED="${ITER_IOS_DERIVED:-$ROOT/build/DerivedData-rebuild-ios}"
RUNTIME_NAME="${ITER_IOS_RUNTIME:-iOS 27.2}"
DEVICE="${ITER_IOS_DEVICE:-Iter Rebuild}"
CAP="${ITER_IOS_TIMEOUT:-900}"; GRACE="${ITER_IOS_GRACE:-15}"
case "$CAP$GRACE" in ''|*[!0-9]*) echo "ITER_IOS_TIMEOUT and ITER_IOS_GRACE must be whole seconds (got: $CAP, $GRACE)" >&2; exit 2 ;; esac

# ios_verdict LOG [RUNNER_STATUS]: the whole decision on one xctest log. Prints one line, returns 0 for PASS and 1 for FAIL.
# A pass is never inferred from the absence of an error line: it needs a summary line, a test count above zero, and no failure.
ios_verdict() {
  local log="$1" rc="${2:-0}" why=() swt_line swt_n=0 swt_runs swt_failed_runs xc_line xc_n=0 xc_f=0 marks issues xc_start xc_end sig keep
  if [ ! -s "$log" ]; then echo "test-ios: FAIL, the log is missing or empty ($log)"; return 1; fi
  # One byte-wise pass keeps the few lines that matter. A normal log is under 100 KB; a hung run leaves gigabytes of "AttributeGraph:
  # cycle" lines (19 GB seen), so a log over 20 MB is read at its first and last 5 MB only: the run's closing lines are at the end.
  keep="$(mktemp "${TMPDIR:-/tmp}/test-ios-verdict.XXXXXX")"
  if [ "$(wc -c < "$log" | tr -d ' ')" -le 20000000 ]; then cat "$log"; else head -c 5000000 "$log"; tail -c 5000000 "$log"; fi \
    | LC_ALL=C grep -aE "^Child process terminated with signal|Test run with [0-9]+ tests? in |^◇ Test run started|^✘|recorded an issue|Executed [0-9]+ tests?, with|^Test Suite '(All|Selected) tests' " > "$keep" || true
  case "$rc" in
    0) ;;
    124) why+=("the runner overstayed its cap (${CAP:-900} s) and was ended by TERM, then KILL (status 124)") ;;
    *) if [ "$rc" -gt 128 ] 2>/dev/null; then why+=("the runner died on signal $((rc - 128)) (status $rc)"); else why+=("the runner exited with status $rc"); fi ;;
  esac
  sig="$(grep -m1 "^Child process terminated with signal" "$keep" || true)"; [ -n "$sig" ] && why+=("the log says: $sig")
  # Swift Testing: its own run line, "✔ Test run with 99 tests in 17 suites passed after ..." or "✘ ... failed after ... with 2 issues."
  swt_line="$(grep -E "Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)" "$keep" | tail -1 || true)"
  swt_runs="$(grep -cE "Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)" "$keep" || true)"
  swt_failed_runs="$(grep -cE "Test run with [0-9]+ tests? in [0-9]+ suites? failed" "$keep" || true)"
  [ -n "$swt_line" ] && swt_n="$(printf '%s' "$swt_line" | sed -E 's/.*Test run with ([0-9]+) tests?.*/\1/')"
  if [ "$swt_failed_runs" -gt 0 ]; then why+=("Swift Testing reports a failed run: ${swt_line:0:110}"); fi
  if grep -q "^◇ Test run started" "$keep" && [ "$swt_runs" -eq 0 ]; then why+=("Swift Testing started a run and never summarised it (killed, crashed or hung)"); fi
  marks="$(grep -c "^✘" "$keep" || true)"; issues="$(grep -c "recorded an issue" "$keep" || true)"
  [ "$marks" -gt 0 ] && why+=("$marks log lines start with ✘")
  [ "$issues" -gt 0 ] && why+=("$issues tests recorded an issue")
  # XCTest: the last "Executed N tests, with M failures" line is the bundle's total, if the run's closing line is there.
  xc_line="$(grep -E "Executed [0-9]+ tests?, with [0-9]+ failures?" "$keep" | tail -1 || true)"
  if [ -n "$xc_line" ]; then
    xc_n="$(printf '%s' "$xc_line" | sed -E 's/.*Executed ([0-9]+) tests?, with ([0-9]+) failures?.*/\1/')"
    xc_f="$(printf '%s' "$xc_line" | sed -E 's/.*Executed ([0-9]+) tests?, with ([0-9]+) failures?.*/\2/')"
  fi
  [ "$xc_f" -gt 0 ] && why+=("XCTest reports $xc_f failures")
  xc_start="$(grep -cE "^Test Suite '(All|Selected) tests' started" "$keep" || true)"; xc_end="$(grep -cE "^Test Suite '(All|Selected) tests' (passed|failed) at" "$keep" || true)"
  [ "$xc_start" -gt "$xc_end" ] && why+=("XCTest started its run and never finished it")
  if [ -z "$swt_line" ] && [ -z "$xc_line" ]; then why+=("no summary line of either framework in the log")
  elif [ $((swt_n + xc_n)) -eq 0 ]; then why+=("no test ran (0 Swift Testing tests, 0 XCTest tests)"); fi
  rm -f "$keep"
  if [ "${#why[@]}" -eq 0 ]; then echo "test-ios: PASS, $swt_n Swift Testing tests, $xc_n XCTest tests"; return 0; fi
  local msg="" w; for w in "${why[@]}"; do msg="${msg:+$msg; }$w"; done
  echo "test-ios: FAIL, $msg (Swift Testing $swt_n tests, XCTest $xc_n tests; log: $log)"
  return 1
}
# ---- The cap. `timeout 900 xcrun simctl spawn …` never ended a run: `timeout` sends TERM once, `simctl spawn` ignores it, and the agent it started inside the simulator is not
# its child (seen on 25 Dec: a run at 16 minutes under a 15-minute cap). capped_spawn runs the runner through Tests/Input/Tools/capped_run.py: at the cap it sends TERM to the run's own
# pids, waits ITER_IOS_GRACE seconds (default 15) and sends KILL, then the same to the xctest agent the spawn started inside the simulator (found only through the bundle's ABSOLUTE path
# and "/Agents/xctest" on its command line); every pid is re-checked with `ps` just before each signal. Status 124 when the cap ended it, which `ios_verdict` reads as FAIL whatever the log says.
# capped_spawn BUNDLE LOG CMD...: CMD with its output in LOG, under the cap; returns CMD's status, or 124.
capped_spawn() {
  local bundle="$1" log="$2"; shift 2
  python3 -I "$ROOT/Tests/Input/Tools/capped_run.py" "$CAP" --grace "$GRACE" --also-match "$bundle" -- "$@" > "$log" 2>&1
}
# --self-test-cap: no simulator, no build. A fake runner that ignores TERM (as `simctl spawn` does) starts a fake agent that ignores it too, detached, with a bundle path in its command line,
# and prints a summary that says "passed". It overstays a 3 s cap. The run must be ended (status 124), nothing of it may be left, an unrelated process must be left alone, and the verdict
# must be FAIL although the log says passed. A control: the same log from a runner that finishes in time is PASS.
if [ "${1:-}" = "--self-test-cap" ]; then
  ST="$ROOT/build/ios-cap-selftest"; rm -rf "$ST"; mkdir -p "$ST/Agents"
  printf '%s\n' '#!/bin/bash' 'trap "" TERM' 'while true; do sleep 1; done' > "$ST/Agents/xctest"
  printf '%s\n' '#!/bin/bash' "trap '' TERM" "( set -m; nohup /bin/bash $ST/Agents/xctest $ST/Fake.xctest >/dev/null 2>&1 & )" \
    "echo 'Test run with 4 tests in 1 suites passed after 0.004 seconds'" 'while true; do sleep 1; done' > "$ST/runner.sh"
  printf '%s\n' '#!/bin/bash' "echo 'Test run with 4 tests in 1 suites passed after 0.004 seconds'" > "$ST/runner-ok.sh"
  chmod +x "$ST"/*.sh "$ST/Agents/xctest"
  CAP=3; GRACE=2; sleep 600 & STRANGER=$!
  echo "== self-test of the cap: a fake runner that ignores TERM, cap ${CAP} s, grace ${GRACE} s"
  T0=$SECONDS; RC=0; capped_spawn "$ST/Fake.xctest" "$ST/overstay.log" /bin/bash "$ST/runner.sh" || RC=$?
  TOOK=$((SECONDS - T0)); sleep 1
  LEFT="$(ps -axo pid=,command= | grep -F "$ST" | grep -v grep || true)"
  if kill -0 $STRANGER 2>/dev/null; then ALIVE=yes; else ALIVE=no; fi
  kill $STRANGER 2>/dev/null || true; wait $STRANGER 2>/dev/null || true
  V1="$(ios_verdict "$ST/overstay.log" "$RC" || true)"
  echo "self-test: the run ended with status $RC after ${TOOK} s; its log says: $(grep -c 'Test run with .* passed' "$ST/overstay.log") summary line(s) saying passed"
  echo "self-test: processes of the fake run still alive: ${LEFT:-none}; the unrelated process was left alone: $ALIVE"
  echo "self-test: verdict of the overstaying run: $V1"
  RC2=0; capped_spawn "$ST/Fake.xctest" "$ST/ok.log" /bin/bash "$ST/runner-ok.sh" || RC2=$?
  V2="$(ios_verdict "$ST/ok.log" "$RC2" || true)"
  echo "self-test: control, a runner that finishes in time (status $RC2): $V2"
  rm -rf "$ST"
  if [ "$RC" -eq 124 ] && [ "$TOOK" -le $((CAP + GRACE + 6)) ] && [ -z "$LEFT" ] && [ "$ALIVE" = yes ] && [[ "$V1" == "test-ios: FAIL"* ]] && [[ "$V1" == *"overstayed its cap"* ]] \
     && [ "$RC2" -eq 0 ] && [[ "$V2" == "test-ios: PASS"* ]]; then
    echo "test-ios: SELF-TEST PASS, a run that overstayed its cap was ended (status 124, ${TOOK} s) and judged FAIL although its log said passed; a run in time was judged PASS"; exit 0
  fi
  echo "test-ios: SELF-TEST FAIL, see the lines above"; exit 1
fi
if [ "${1:-}" = "--verdict" ]; then ios_verdict "${2:?--verdict needs a log path}" "${3:-0}"; exit $?; fi

# rig_one_device_guard and sim_lock_guard (RULES-W1 rule I): sourced before the first line that can create or boot a device.
. "$ROOT/scripts/rig-sim.sh"
RUNTIMES_JSON="$(xcrun simctl list runtimes -j)"
RUNTIME_ID="$(printf '%s' "$RUNTIMES_JSON" | python3 -c '
import json, sys
name = sys.argv[1]
for r in json.load(sys.stdin)["runtimes"]:
    if r.get("name") == name and r.get("isAvailable", True):
        print(r["identifier"]); break
' "$RUNTIME_NAME")"
[ -n "$RUNTIME_ID" ] || { echo "No available runtime named \"$RUNTIME_NAME\"; list them with: xcrun simctl list runtimes" >&2; exit 1; }

if [ -z "${ITER_IOS_UDID:-}" ]; then
  find_device() {
    xcrun simctl list devices -j | python3 -c '
import json, sys
rid, name = sys.argv[1], sys.argv[2]
for d in json.load(sys.stdin)["devices"].get(rid, []):
    if d["name"] == name and d.get("isAvailable", True):
        print(d["udid"]); break
' "$RUNTIME_ID" "$DEVICE"
  }
  ITER_IOS_UDID="$(find_device)"
  if [ -z "$ITER_IOS_UDID" ]; then
    # First device type the runtime supports (creating a device does not boot it).
    TYPE_ID="$(printf '%s' "$RUNTIMES_JSON" | python3 -c '
import json, sys
for r in json.load(sys.stdin)["runtimes"]:
    if r["identifier"] == sys.argv[1]:
        print(r["supportedDeviceTypes"][0]["identifier"]); break
' "$RUNTIME_ID")"
    [ -n "$TYPE_ID" ] || { echo "Runtime $RUNTIME_ID lists no supported device types" >&2; exit 1; }
    sim_lock_guard
    ITER_IOS_UDID="$(xcrun simctl create "$DEVICE" "$TYPE_ID" "$RUNTIME_ID")"
  fi
fi

# Refuse the iOS 27.0 runtime, whatever way the device was chosen.
DEVICE_RUNTIME="$(xcrun simctl list devices -j | python3 -c '
import json, sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    if any(d["udid"] == sys.argv[1] for d in ds):
        print(rid); break
' "$ITER_IOS_UDID")"
[ -n "$DEVICE_RUNTIME" ] || { echo "No simulator with udid $ITER_IOS_UDID" >&2; exit 1; }
case "$DEVICE_RUNTIME" in
  *iOS-27-0*) echo "Refusing to use $ITER_IOS_UDID: it is on the iOS 27.0 runtime ($DEVICE_RUNTIME)" >&2; exit 1 ;;
esac

if [ "${1:-}" = "--print-device" ]; then
  echo "runtime: $RUNTIME_NAME ($DEVICE_RUNTIME)"
  echo "device:  $DEVICE"
  echo "udid:    $ITER_IOS_UDID"
  exit 0
fi

# One simulator at a time (the lane's rule): another device that is up, or on its way up, stops the run here, before the package tests, the
# boot or the build, with exit 2. This script shuts nothing down; the device it leaves booted is its own, and the caller shuts it down
# (`xcrun simctl shutdown all`) before the next simulator script.
sim_lock_guard
rig_one_device_guard "$ITER_IOS_UDID" || exit $?

if [ -z "${ITER_IOS_SKIP_PACKAGE:-}" ]; then
  echo "== Packages/Iter (swift test)"
  ( cd Packages/Iter && swift test -j "$JOBS" 2>&1 | grep -E "Test run with|error:|recorded an issue" )
fi

STATE="$(xcrun simctl list devices | grep "$ITER_IOS_UDID" | sed -E 's/.*\((Booted|Shutdown|[A-Za-z ]+)\) *$/\1/')"
if [ "$STATE" != "Booted" ]; then xcrun simctl boot "$ITER_IOS_UDID"; xcrun simctl bootstatus "$ITER_IOS_UDID" >/dev/null; fi

echo "== iOS app (build-for-testing on $DEVICE, $RUNTIME_NAME, $ITER_IOS_UDID)"
xcodegen generate --quiet
xcodebuild build-for-testing -project Iter.xcodeproj -scheme "Iter iOS" -destination "platform=iOS Simulator,id=$ITER_IOS_UDID" \
  -derivedDataPath "$DERIVED" -jobs "$JOBS" 2>&1 | grep -E "error:|TEST BUILD (SUCCEEDED|FAILED)" | sort -u | head -30
PRODUCTS="$DERIVED/Build/Products/Debug-iphonesimulator"
APP="$PRODUCTS/Iter.app"
BUNDLE="$APP/PlugIns/IterAppTests iOS.xctest"
[ -d "$BUNDLE" ] || { echo "No test bundle at $BUNDLE (build failed?)" >&2; exit 1; }

P="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer"
export SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="$P/Library/Frameworks:$P/Library/PrivateFrameworks:$APP:$PRODUCTS/PackageFrameworks:$PRODUCTS"
export SIMCTL_CHILD_DYLD_LIBRARY_PATH="$P/usr/lib:$APP"
export SIMCTL_CHILD_ITER_REPO_ROOT="$ROOT"
while IFS='=' read -r name value; do
  case "$name" in ITER_SNAPSHOT_*|ITER_TEST_*) export "SIMCTL_CHILD_$name=$value" ;; esac
done < <(env)
LOG="$DERIVED/IterAppTests-$$.log"
echo "== xctest (log: $LOG)"
cd /tmp
RUNNER_RC=0
if [ -n "${ITER_IOS_FILTER:-}" ]; then
  capped_spawn "$BUNDLE" "$LOG" xcrun simctl spawn "$ITER_IOS_UDID" "$P/Library/Xcode/Agents/xctest" -XCTest "$ITER_IOS_FILTER" "$BUNDLE" || RUNNER_RC=$?
else
  capped_spawn "$BUNDLE" "$LOG" xcrun simctl spawn "$ITER_IOS_UDID" "$P/Library/Xcode/Agents/xctest" "$BUNDLE" || RUNNER_RC=$?
fi
grep -E "Test run with|^✘|recorded an issue|error:|Executed" "$LOG" | cut -c1-240 | tail -40 || true
ios_verdict "$LOG" "$RUNNER_RC"
