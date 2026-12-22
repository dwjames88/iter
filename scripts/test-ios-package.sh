#!/bin/zsh
# Runs one Packages/Iter test target on an iOS Simulator, headless: `xcodebuild build-for-testing` for the package scheme,
# then `simctl spawn … xctest` on a simulator that is already booted (or booted here with simctl, never Simulator.app).
# `xcodebuild test` hung before reaching the runner on this Mac, so this route is used instead.
#   scripts/test-ios-package.sh IterScreensTests                 run the whole target
#   scripts/test-ios-package.sh IterScreensTests Some.XCTestCase   an XCTest filter (Swift Testing runs the whole target)
# Env: ITER_IOS_UDID (default: the "Iter Rebuild" device on iOS 27.2, refused if on iOS 27.0), ITER_IOS_PKG_DERIVED (derived
# data, default build/DerivedData-ios-package), and any ITER_* variable is passed into the test process
# (e.g. ITER_SNAPSHOT_RECORD=1). Uses Xcode.app (iOS 27.2 SDK) unless DEVELOPER_DIR is set.
#   scripts/test-ios-package.sh --verdict LOG [STATUS]         judge an existing xctest log the way a run does (STATUS = the runner's
#                                                              exit status, default 0): prints the verdict line, exits 0 only on PASS
# EXIT STATUS: 0 only when the tests were actually checked and passed, by the rule of `ios_verdict` in scripts/test-ios.sh: this run's
# build succeeded (the target's earlier bundle is removed first and a failed build stops before any test, so an old bundle is never
# run), the runner ended normally (not the 900 s timeout, not a crash), at least one test ran, neither Swift Testing nor XCTest
# reported a failure, and no snapshot reference was recorded unasked ("Snapshot: recorded" while no ITER_*RECORD* variable is 1).
# The last line printed is the script's own verdict, "test-ios-package: PASS, N Swift Testing tests, M XCTest tests" or
# "test-ios-package: FAIL, <why> ..."; quote that line, not a grep. ITER_IOS_PKG_DERIVED must lie inside this repository's build/.
set -euo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# verdict LOG [RUNNER_STATUS]: the whole decision on one xctest log, by the rule and in the form of `ios_verdict` in scripts/test-ios.sh,
# plus one case of this script's own: a reference recorded unasked. Prints one line, returns 0 for PASS and 1 for FAIL.
# A pass is never inferred from the absence of an error line: it needs a summary line, a test count above zero, and no failure.
verdict() {
  local log="$1" rc="${2:-0}" swt_line swt_n=0 swt_runs swt_failed_runs xc_line xc_n=0 xc_f=0 marks issues xc_start xc_end sig keep
  local recorded asked=0 v msg="" w
  local -a why
  if [ ! -s "$log" ]; then echo "test-ios-package: FAIL, the log is missing or empty ($log)"; return 1; fi
  # One byte-wise pass keeps the few lines that matter; a log over 20 MB (a hung run) is read at its first and last 5 MB only.
  keep="$(mktemp "${TMPDIR:-/tmp}/test-ios-package-verdict.XXXXXX")"
  if [ "$(wc -c < "$log" | tr -d ' ')" -le 20000000 ]; then cat "$log"; else head -c 5000000 "$log"; tail -c 5000000 "$log"; fi \
    | LC_ALL=C grep -aE "^Child process terminated with signal|Test run with [0-9]+ tests? in |^◇ Test run started|^✘|recorded an issue|Executed [0-9]+ tests?, with|^Test Suite '(All|Selected) tests' |Snapshot: recorded " > "$keep" || true
  case "$rc" in
    0) ;;
    124) why+=("the runner hit its 900 s timeout and was killed") ;;
    *) if [ "$rc" -gt 128 ] 2>/dev/null; then why+=("the runner died on signal $((rc - 128)) (status $rc)"); else why+=("the runner exited with status $rc"); fi ;;
  esac
  sig="$(grep -m1 "^Child process terminated with signal" "$keep" || true)"; [ -n "$sig" ] && why+=("the log says: $sig")
  swt_line="$(grep -E "Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)" "$keep" | tail -1 || true)"
  swt_runs="$(grep -cE "Test run with [0-9]+ tests? in [0-9]+ suites? (passed|failed)" "$keep" || true)"
  swt_failed_runs="$(grep -cE "Test run with [0-9]+ tests? in [0-9]+ suites? failed" "$keep" || true)"
  [ -n "$swt_line" ] && swt_n="$(printf '%s' "$swt_line" | sed -E 's/.*Test run with ([0-9]+) tests?.*/\1/')"
  if [ "$swt_failed_runs" -gt 0 ]; then why+=("Swift Testing reports a failed run: ${swt_line:0:110}"); fi
  if grep -q "^◇ Test run started" "$keep" && [ "$swt_runs" -eq 0 ]; then why+=("Swift Testing started a run and never summarised it (killed, crashed or hung)"); fi
  marks="$(grep -c "^✘" "$keep" || true)"; issues="$(grep -c "recorded an issue" "$keep" || true)"
  [ "$marks" -gt 0 ] && why+=("$marks log lines start with ✘")
  [ "$issues" -gt 0 ] && why+=("$issues tests recorded an issue")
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
  # This script's own case: a reference written while no recording switch is on is a failure, whatever the tests said.
  recorded="$(grep -c "Snapshot: recorded " "$keep" || true)"
  for v in ${(k)parameters[(I)ITER_*RECORD*]}; do if [ "${(P)v}" = 1 ]; then asked=1; fi; done
  if [ "$recorded" -gt 0 ] && [ "$asked" -eq 0 ]; then why+=("$recorded snapshot references were recorded and no ITER_*RECORD* variable is 1 (see git status under Design/snapshots/)"); fi
  rm -f "$keep"
  if [ "${#why[@]}" -eq 0 ]; then echo "test-ios-package: PASS, $swt_n Swift Testing tests, $xc_n XCTest tests"; return 0; fi
  for w in "${why[@]}"; do msg="${msg:+$msg; }$w"; done
  echo "test-ios-package: FAIL, $msg (Swift Testing $swt_n tests, XCTest $xc_n tests; log: $log)"
  return 1
}
if [ "${1:-}" = "--verdict" ]; then if verdict "${2:?--verdict needs a log path}" "${3:-0}"; then exit 0; fi; exit 1; fi
TARGET="${1:?usage: test-ios-package.sh <TestTarget> [filter]}"
FILTER="${2:-}"
[[ "$TARGET" =~ '^[A-Za-z0-9_]+$' ]] || { echo "Not a test target's name: $TARGET" >&2; exit 2; }
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DERIVED="${ITER_IOS_PKG_DERIVED:-$ROOT/build/DerivedData-ios-package}"
[[ "$DERIVED" == /* ]] || DERIVED="$ROOT/Packages/Iter/$DERIVED"   # as xcodebuild reads it, from Packages/Iter
[[ "${DERIVED:A}/" == "${ROOT:A}/build/"?* ]] \
  || { echo "ITER_IOS_PKG_DERIVED must lie inside $ROOT/build/ (got: $DERIVED): the target's earlier bundle there is removed before each build" >&2; exit 2; }
# build_for_testing PACKAGE_DIR SCHEME DERIVED BUNDLE: this run's bundle or none. The bundle an earlier build left is removed first, the
# build's own exit status decides (not the filter after it), and a failed build ends the script here with its verdict, before any test.
build_for_testing() {
  local dir="$1" scheme="$2" derived="$3" bundle="$4" rc
  [[ "${bundle:A}" == "${ROOT:A}/build/"?*.xctest ]] || { echo "Refusing to remove $bundle: not a .xctest inside $ROOT/build/" >&2; exit 2; }
  if [ -e "$bundle" ]; then rm -rf "$bundle"; fi
  set +e
  (cd "$dir" && xcodebuild build-for-testing -scheme "$scheme" -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$derived" \
    -jobs "$JOBS" -quiet 2>&1) | { grep -E "error:" | grep -v "exit code 0 but produced no further output" | sed -n '1,20p'; }
  rc=${pipestatus[1]}
  set -e
  if [ "$rc" -ne 0 ]; then echo "test-ios-package: FAIL, the build failed (xcodebuild exit $rc); no test ran"; exit 1; fi
  [ -d "$bundle" ] || { echo "test-ios-package: FAIL, the build made no test bundle at $bundle; no test ran"; exit 1; }
}
UDID="${ITER_IOS_UDID:-$(ITER_IOS_RUNTIME="${ITER_IOS_RUNTIME:-iOS 27.2}" "$ROOT/scripts/test-ios.sh" --print-device | awk '/^udid:/{print $2}')}"
case "$(xcrun simctl list devices -j | python3 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    if any(d["udid"]==sys.argv[1] for d in ds): print(rid)' "$UDID")" in
  *iOS-27-0*) echo "Refusing $UDID: iOS 27.0 runtime" >&2; exit 1 ;;
esac
STATE="$(xcrun simctl list devices | grep "$UDID" | sed -E 's/.*\((Booted|Shutdown|[A-Za-z ]+)\) *$/\1/')"
if [ "$STATE" != "Booted" ]; then xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" >/dev/null; fi

echo "== build-for-testing ($TARGET, $UDID)"
BUNDLE="$DERIVED/Build/Products/Debug-iphonesimulator/$TARGET.xctest"
build_for_testing "$ROOT/Packages/Iter" Iter-Package "$DERIVED" "$BUNDLE"
P="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer"
export SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="$P/Library/Frameworks:$P/Library/PrivateFrameworks:$P/usr/lib:$DERIVED/Build/Products/Debug-iphonesimulator/PackageFrameworks:$DERIVED/Build/Products/Debug-iphonesimulator"
export SIMCTL_CHILD_DYLD_LIBRARY_PATH="$P/usr/lib"
for v in ${(k)parameters[(I)ITER_*]}; do export "SIMCTL_CHILD_$v=${(P)v}"; done
LOG="$DERIVED/$TARGET-$$.log"
echo "== xctest (log: $LOG)"
cd /tmp
RUNNER_RC=0
if [ -n "$FILTER" ]; then
  timeout 900 xcrun simctl spawn "$UDID" "$P/Library/Xcode/Agents/xctest" -XCTest "$FILTER" "$BUNDLE" > "$LOG" 2>&1 || RUNNER_RC=$?
else
  timeout 900 xcrun simctl spawn "$UDID" "$P/Library/Xcode/Agents/xctest" "$BUNDLE" > "$LOG" 2>&1 || RUNNER_RC=$?
fi
grep -E "Test run with|^✘|recorded an issue|error:|Executed|Snapshot: recorded " "$LOG" | cut -c1-240 | tail -40 || true
verdict "$LOG" "$RUNNER_RC"
