#!/bin/zsh
# Runs one Packages/Iter test target on an iOS Simulator, headless: `xcodebuild build-for-testing` for the package scheme,
# then `simctl spawn … xctest` on a simulator that is already booted (or booted here with simctl, never Simulator.app).
# `xcodebuild test` hung before reaching the runner on this Mac, so this route is used instead.
#   scripts/test-ios-package.sh IterScreensTests                 run the whole target
#   scripts/test-ios-package.sh IterScreensTests Some.XCTestCase   an XCTest filter (a Swift Testing test runs only if named as Module.Suite)
#   ITER_SWIFT_TESTING_SUITES="CostsViewTests CostsAccessibilityTests" scripts/test-ios-package.sh IterScreensTests
#                                                                  only these Swift Testing suites: the suites form, below
# Env: ITER_IOS_PKG_TIMEOUT (the runner's cap in seconds, default 900) and ITER_IOS_PKG_GRACE (seconds between TERM and KILL, default 15), ITER_IOS_UDID (default: the "Iter Rebuild" device on iOS 27.2, refused if on iOS 27.0), ITER_IOS_PKG_DERIVED (derived
# data, default build/DerivedData-ios-package), and any ITER_* variable is passed into the test process
# (e.g. ITER_SNAPSHOT_RECORD=1). Uses Xcode.app (iOS 27.2 SDK) unless DEVELOPER_DIR is set.
#   scripts/test-ios-package.sh --self-test-cap                 shows a run that overstays its cap being ended and judged FAIL (no simulator, no build)
#   scripts/test-ios-package.sh --verdict LOG [STATUS]         judge an existing xctest log the way a run does (STATUS = the runner's
#                                                              exit status, default 0): prints the verdict line, exits 0 only on PASS
# EXIT STATUS: 0 only when the tests were actually checked and passed, by the rule of `ios_verdict` in scripts/test-ios.sh: this run's
# build succeeded (the target's earlier bundle is removed first and a failed build stops before any test, so an old bundle is never
# run), the runner ended normally (not ended by the cap, not a crash), at least one test ran, neither Swift Testing nor XCTest
# reported a failure, and no snapshot reference was recorded unasked ("Snapshot: recorded" while no ITER_*RECORD* variable is 1).
# The last line printed is the script's own verdict, "test-ios-package: PASS, N Swift Testing tests, M XCTest tests" or
# "test-ios-package: FAIL, <why> ..."; quote that line, not a grep. ITER_IOS_PKG_DERIVED must lie inside this repository's build/.
# The suites form: ITER_SWIFT_TESTING_SUITES, once set (even to nothing, which is refused), selects it. It names suites by their type
# names, separated by spaces or commas (a suite with an @Suite("…") display name is found in the log under that name), and takes no
# second argument; each must be declared or extended in Tests/<target>. Before the target's bundle is built, a canary package under
# build/ must show that the agent runs exactly the two of its three suites it is given (exit 3 if not); after the run the script
# exits 3 if any suite outside the list started or was skipped, or if a file appeared under Design/snapshots/ while no ITER_*RECORD*
# variable is 1, exits 1 if a named suite did not run, and otherwise gives the verdict above. It deletes or restores nothing a run wrote.
# One simulator at a time: if any simulator other than its own device is up (Booted, Booting, or a state simctl names that is not
# Shutdown, Shutting Down or Creating), it names each and exits 2 before it boots or builds anything; it exits 1 if it cannot read the list.
# It shuts nothing down. A blank ITER_IOS_UDID, or no device found for the default, is refused with exit 2 before that.
set -euo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/scripts/rig-sim.sh"   # sim_lock_guard (RULES-W1 rule I)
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
    124) why+=("the runner overstayed its cap (${CAP:-900} s) and was ended by TERM, then KILL (status 124)") ;;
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
# ---- The cap. `timeout 900 xcrun simctl spawn …` never ended a run: `timeout` sends TERM once, `simctl spawn` ignores it, and the agent it started inside the
# simulator is not its child (seen on 25 Dec: a run at 16 minutes under a 15-minute cap). capped_spawn runs the runner through Tests/Input/Tools/capped_run.py, which at the cap
# sends TERM to the run's own pids, waits ITER_IOS_PKG_GRACE seconds (default 15) and sends KILL; then the same to the xctest agent the spawn started inside the simulator,
# found by its bundle's path in its command line; each pid only after `ps` shows this worktree's path or simctl in its command line. Status 124 when the cap ended it,
# which `verdict` always reads as FAIL, whatever the log says.
CAP="${ITER_IOS_PKG_TIMEOUT:-900}"; GRACE="${ITER_IOS_PKG_GRACE:-15}"
case "$CAP$GRACE" in ''|*[!0-9]*) echo "ITER_IOS_PKG_TIMEOUT and ITER_IOS_PKG_GRACE must be whole seconds (got: $CAP, $GRACE)" >&2; exit 2 ;; esac
# capped_spawn BUNDLE LOG CMD...: CMD with its output in LOG, under the cap; returns CMD's status, or 124.
capped_spawn() {
  local bundle="$1" log="$2"; shift 2
  python3 -I "$ROOT/Tests/Input/Tools/capped_run.py" "$CAP" --grace "$GRACE" --also-match "$bundle" -- "$@" > "$log" 2>&1
}
# --self-test-cap: no simulator, no build. A fake runner that ignores TERM (as `simctl spawn` does) starts a fake agent that ignores it too, detached, with a bundle path in its
# command line, and prints a summary that says "passed". It overstays a 3 s cap. The run must be ended (status 124), nothing of it may be left, an unrelated process must
# be left alone, and the verdict must be FAIL although the log says passed. A control: the same log from a runner that finishes in time is PASS.
if [ "${1:-}" = "--self-test-cap" ]; then
  ST="$ROOT/build/ios-package-cap-selftest"; rm -rf "$ST"; mkdir -p "$ST"
  mkdir -p "$ST/Agents"
  print -r -- '#!/bin/bash
trap "" TERM
while true; do sleep 1; done' > "$ST/Agents/xctest"
  print -r -- "#!/bin/bash
trap '' TERM
( set -m; nohup /bin/bash $ST/Agents/xctest $ST/Fake.xctest >/dev/null 2>&1 & )
echo 'Test run with 4 tests in 1 suites passed after 0.004 seconds'
while true; do sleep 1; done" > "$ST/runner.sh"
  print -r -- "#!/bin/bash
echo 'Test run with 4 tests in 1 suites passed after 0.004 seconds'" > "$ST/runner-ok.sh"
  chmod +x "$ST"/*.sh "$ST/Agents/xctest"
  CAP=3; GRACE=2; sleep 600 & STRANGER=$!
  echo "== self-test of the cap: a fake runner that ignores TERM, cap ${CAP} s, grace ${GRACE} s"
  T0=$SECONDS; RC=0; capped_spawn "$ST/Fake.xctest" "$ST/overstay.log" /bin/bash "$ST/runner.sh" || RC=$?
  TOOK=$((SECONDS - T0)); sleep 1
  LEFT="$(ps -axo pid=,command= | grep -F "$ST" | grep -v grep || true)"
  if kill -0 $STRANGER 2>/dev/null; then ALIVE=yes; else ALIVE=no; fi
  kill $STRANGER 2>/dev/null || true; wait $STRANGER 2>/dev/null || true
  V1="$(verdict "$ST/overstay.log" "$RC" || true)"
  echo "self-test: the run ended with status $RC after ${TOOK} s; its log says: $(grep -c 'Test run with .* passed' "$ST/overstay.log") summary line(s) saying passed"
  echo "self-test: processes of the fake run still alive: ${LEFT:-none}; the unrelated process was left alone: $ALIVE"
  echo "self-test: verdict of the overstaying run: $V1"
  RC2=0; capped_spawn "$ST/Fake.xctest" "$ST/ok.log" /bin/bash "$ST/runner-ok.sh" || RC2=$?
  V2="$(verdict "$ST/ok.log" "$RC2" || true)"
  echo "self-test: control, a runner that finishes in time (status $RC2): $V2"
  rm -rf "$ST"
  if [ "$RC" -eq 124 ] && [ "$TOOK" -le $((CAP + GRACE + 6)) ] && [ -z "$LEFT" ] && [ "$ALIVE" = yes ] && [[ "$V1" == "test-ios-package: FAIL"* ]] && [[ "$V1" == *"overstayed its cap"* ]] \
     && [ "$RC2" -eq 0 ] && [[ "$V2" == "test-ios-package: PASS"* ]]; then
    echo "test-ios-package: SELF-TEST PASS, a run that overstayed its cap was ended (status 124, ${TOOK} s) and judged FAIL although its log said passed; a run in time was judged PASS"; exit 0
  fi
  echo "test-ios-package: SELF-TEST FAIL, see the lines above"; exit 1
fi
if [ "${1:-}" = "--verdict" ]; then if verdict "${2:?--verdict needs a log path}" "${3:-0}"; then exit 0; fi; exit 1; fi
TARGET="${1:?usage: test-ios-package.sh <TestTarget> [filter]}"
FILTER="${2:-}"
[[ "$TARGET" =~ '^[A-Za-z0-9_]+$' ]] || { echo "Not a test target's name: $TARGET" >&2; exit 2; }
SUITES=()   # the suites form's names; empty for the two forms above
SHOWN=()    # each named suite as Swift Testing's log prints it: its type name, or its @Suite display name in quotes
if (( ${+ITER_SWIFT_TESTING_SUITES} )); then
  [ -z "$FILTER" ] || { echo "ITER_SWIFT_TESTING_SUITES and an XCTest filter are two forms: give one" >&2; exit 2; }
  SUITES=(${=ITER_SWIFT_TESTING_SUITES//,/ })
  (( ${#SUITES} )) || { echo "ITER_SWIFT_TESTING_SUITES names no suite: refused (an empty list would run the whole target)" >&2; exit 2; }
  TESTS="$ROOT/Packages/Iter/Tests/$TARGET"
  [ -d "$TESTS" ] || { echo "No folder Packages/Iter/Tests/$TARGET" >&2; exit 2; }
  for s in $SUITES; do
    [[ "$s" =~ "^[A-Za-z_][A-Za-z0-9_]*$" ]] || { echo "Not a suite's type name: $s" >&2; exit 2; }
    grep -rqwE --include='*.swift' "(struct|class|enum|actor|extension) $s" "$TESTS" || { echo "No suite $s in Packages/Iter/Tests/$TARGET" >&2; exit 2; }
    # The display name of an @Suite("…") on the declaration's line or on the attribute lines just above it, else the type name.
    d=(${(f)"$(find "$TESTS" -name '*.swift' -exec awk -v s="$s" '
      FNR == 1 { n = 0 } { line[++n] = $0 }
      $0 ~ "(struct|class|enum|actor) " s "([^A-Za-z0-9_]|$)" {
        d = ""; for (k = n; k >= 1 && k > n - 4; k--) { if (k < n && line[k] !~ /^[ \t]*@/) break
          if (match(line[k], /@Suite\("[^"]*"/)) { d = substr(line[k], RSTART + 8, RLENGTH - 9); break } }
        print (d == "" ? s : "\"" d "\"") }' {} + | sort -u)"})
    (( ${#d} <= 1 )) || { echo "$s is declared more than once in Packages/Iter/Tests/$TARGET: refused" >&2; exit 2; }
    SHOWN+=("${d[1]:-$s}")
    if [[ "${SHOWN[-1]}" == \"* ]] && (( $(grep -rhoF --include='*.swift' -- "@Suite(${SHOWN[-1]}" "$TESTS" | wc -l) > 1 )); then
      echo "The display name ${SHOWN[-1]} of $s is used by another suite too: refused" >&2; exit 2
    fi
  done
fi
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
UDID="${(U)${UDID//[[:space:]]/}}"   # simctl prints a UDID in capitals; any other spelling would not find its own device
[ -n "$UDID" ] || { echo "No simulator to use: ITER_IOS_UDID is blank, or no device was found; nothing was booted or built" >&2; exit 2; }
case "$(xcrun simctl list devices -j | python3 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    if any(d["udid"]==sys.argv[1] for d in ds): print(rid)' "$UDID" 2>/dev/null)" in
  *iOS-27-0*) echo "Refusing $UDID: iOS 27.0 runtime" >&2; exit 1 ;;
esac
sim_lock_guard   # RULES-W1 rule I: the lane named in ITER_SIM_LANE must own sim.lock, or nothing below runs
# One simulator at a time: another device that is up (or on its way up) stops the run here, before anything is booted or built.
UP="$(xcrun simctl list devices -j | python3 -X utf8 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    for d in ds:
        if d["udid"]!=sys.argv[1] and d["state"] not in ("Shutdown","Shutting Down","Creating"): print("  %s (%s, %s)" % (d.get("name"), d["udid"], d["state"]))' "$UDID" 2>/dev/null)" \
  || { echo "Refusing $UDID: could not read the simulator list (xcrun simctl list devices -j); nothing was booted or built" >&2; exit 1; }
[ -z "$UP" ] || { print -r -- "Refusing $UDID: another simulator is up, and only one may run at a time:
$UP
This script shuts nothing down: whoever booted each one listed shuts it down; then run this again." >&2; exit 2; }
STATE="$(xcrun simctl list devices | grep "$UDID" | sed -E 's/.*\((Booted|Shutdown|[A-Za-z ]+)\) *$/\1/')"
if [ "$STATE" != "Booted" ]; then xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" >/dev/null; fi

if (( ${#SUITES} )); then
  # ---- The suites form, whole. Nothing after this block runs for it; the two forms above never enter it. ----
  P="$(xcrun --sdk iphonesimulator --show-sdk-platform-path)/Developer"
  for v in ${(k)parameters[(I)ITER_*]}; do export "SIMCTL_CHILD_$v=${(P)v}"; done
  # spawn_xctest DERIVED BUNDLE LOG ARG...: the agent on the booted device, run as the two forms run it, with ARG... before the bundle;
  # returns the runner's status, or 124 when the cap ended it (capped_spawn).
  spawn_xctest() {
    local products="$1/Build/Products/Debug-iphonesimulator" bundle="$2" log="$3"; shift 3
    (cd /tmp && export SIMCTL_CHILD_DYLD_FRAMEWORK_PATH="$P/Library/Frameworks:$P/Library/PrivateFrameworks:$P/usr/lib:$products/PackageFrameworks:$products" \
      SIMCTL_CHILD_DYLD_LIBRARY_PATH="$P/usr/lib" && capped_spawn "$bundle" "$log" xcrun simctl spawn "$UDID" "$P/Library/Xcode/Agents/xctest" "$@" "$bundle")
  }
  # suites_in LOG: every suite a Swift Testing log shows started or skipped, sorted, one a line (a display name keeps its quotes).
  suites_in() { sed -nE -e 's/^[^A-Za-z]*Suite (.+) started\.$/\1/p' -e 's/^[^A-Za-z]*Suite (.+) skipped(: .*|\.)$/\1/p' "$1" | sort -u; }
  # scope MODULE SUITE...: the agent's -XCTest value that selects these Swift Testing suites of MODULE: each as MODULE.Suite (a bare
  # name, a slash form or a method form selects nothing, and Swift Testing's own --filter is refused by the agent).
  scope() { local m="$1"; shift; print -r -- "${(j:,:)${@/#/$m.}}"; }
  # put FILE TEXT: writes TEXT to FILE unless it already holds it (so an unchanged canary is not rebuilt).
  put() { [[ -f "$1" && "$(<"$1")" == "$2" ]] || { mkdir -p "${1:h}"; print -r -- "$2" > "$1"; }; }

  # 1. The canary: three suites (one with a display name) and an XCTest case that print their names; given two of the suites by their
  #    type names, the agent must run those two only, or the target is neither built nor run.
  CANARY="$ROOT/build/ios-suites-canary"; CDERIVED="$ROOT/build/DerivedData-ios-suites-canary"
  put "$CANARY/Package.swift" '// swift-tools-version: 6.2
// Written by scripts/test-ios-package.sh (the suites form): proves the xctest agent runs only the Swift Testing suites it is given.
import PackageDescription
let package = Package(name: "IterSuitesCanary", platforms: [.macOS(.v26), .iOS(.v26)], targets: [.testTarget(name: "IterSuitesCanaryTests")])'
  put "$CANARY/Tests/IterSuitesCanaryTests/Canary.swift" 'import Testing
import XCTest

@Suite struct CanaryAlpha {
    @Test func alphaOne() { print("CANARY CanaryAlpha.alphaOne") }
    @Test func alphaTwo() { print("CANARY CanaryAlpha.alphaTwo") }
}

@Suite struct CanaryBeta {
    @Test func betaOne() { print("CANARY CanaryBeta.betaOne") }
}

@Suite("Canary gamma") struct CanaryGamma {
    @Test func gammaOne() { print("CANARY CanaryGamma.gammaOne") }
}

final class CanaryXCTests: XCTestCase {
    func testOne() { print("CANARY CanaryXCTests.testOne") }
}'
  echo "== canary build-for-testing ($UDID)"
  CBUNDLE="$CDERIVED/Build/Products/Debug-iphonesimulator/IterSuitesCanaryTests.xctest"
  build_for_testing "$CANARY" IterSuitesCanary-Package "$CDERIVED" "$CBUNDLE"
  CLOG="$CDERIVED/canary-$$.log"
  spawn_xctest "$CDERIVED" "$CBUNDLE" "$CLOG" -XCTest "$(scope IterSuitesCanaryTests CanaryAlpha CanaryGamma)" || true
  if [ "$(suites_in "$CLOG")" != "$(print -rl -- CanaryAlpha '"Canary gamma"' | sort -u)" ] || ! grep -qE "Test run with 3 tests in 2 suites passed" "$CLOG" \
     || grep -qE "CANARY Canary(Beta|XCTests)" "$CLOG"; then
    echo "test-ios-package: FAIL, the canary shows this agent does not run only the suites it is given; $TARGET was not built or run (log: $CLOG)"; exit 3
  fi
  echo "== canary: the agent ran CanaryAlpha and CanaryGamma (\"Canary gamma\") and nothing else"

  # 2. The target's bundle, this run's own (build_for_testing).
  echo "== build-for-testing ($TARGET, $UDID)"
  BUNDLE="$DERIVED/Build/Products/Debug-iphonesimulator/$TARGET.xctest"
  build_for_testing "$ROOT/Packages/Iter" Iter-Package "$DERIVED" "$BUNDLE"

  # 3. The run, between two readings of git status under Design/snapshots/.
  LOG="$DERIVED/$TARGET-suites-$$.log"
  BEFORE="$(git -C "$ROOT" status --porcelain -uall -- Design/snapshots | sort)"
  echo "== xctest, suites ${(j:, :)SUITES} (log: $LOG)"
  RC=0; spawn_xctest "$DERIVED" "$BUNDLE" "$LOG" -XCTest "$(scope "$TARGET" $SUITES)" || RC=$?
  grep -E "Test run with|^✘|recorded an issue|error:|Executed|Snapshot: recorded " "$LOG" | cut -c1-240 | tail -40 || true
  AFTER="$(git -C "$ROOT" status --porcelain -uall -- Design/snapshots | sort)"

  # 4. The verdict: the guards of this form first, then the rule of the two forms.
  RAN=(${(f)"$(suites_in "$LOG")"}); OUTSIDE=(${RAN:|SHOWN}); MISSING=(${SHOWN:|RAN})
  WROTE=(${(f)"$(comm -13 <(print -r -- "$BEFORE") <(print -r -- "$AFTER"))"})
  RECORDING=0; for v in ${(k)parameters[(I)ITER_*RECORD*]}; do if [ "${(P)v}" = 1 ]; then RECORDING=1; fi; done
  echo "== suites named: ${(j:, :)SUITES} (the log prints them as ${(j:, :)SHOWN})"
  echo "== suites that ran or were skipped: ${(j:, :)RAN}"
  if (( ${#WROTE} )); then echo "== new or changed under Design/snapshots/ (left as they are):"; print -rl -- $WROTE; fi
  if (( ${#OUTSIDE} )); then
    echo "test-ios-package: FAIL, suites outside ITER_SWIFT_TESTING_SUITES ran: ${(j:, :)OUTSIDE}; delete nothing and report it (log: $LOG)"; exit 3
  fi
  if (( ${#WROTE} && ! RECORDING )); then
    echo "test-ios-package: FAIL, files appeared under Design/snapshots/ (listed above) and no ITER_*RECORD* variable is 1; delete nothing and report it"; exit 3
  fi
  if (( ${#MISSING} )); then echo "test-ios-package: FAIL, named but did not run: ${(j:, :)MISSING} (log: $LOG)"; exit 1; fi
  if verdict "$LOG" "$RC"; then exit 0; fi
  exit 1
fi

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
  capped_spawn "$BUNDLE" "$LOG" xcrun simctl spawn "$UDID" "$P/Library/Xcode/Agents/xctest" -XCTest "$FILTER" "$BUNDLE" || RUNNER_RC=$?
else
  capped_spawn "$BUNDLE" "$LOG" xcrun simctl spawn "$UDID" "$P/Library/Xcode/Agents/xctest" "$BUNDLE" || RUNNER_RC=$?
fi
grep -E "Test run with|^✘|recorded an issue|error:|Executed|Snapshot: recorded " "$LOG" | cut -c1-240 | tail -40 || true
verdict "$LOG" "$RUNNER_RC"
