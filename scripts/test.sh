#!/bin/bash
# The one-stop test runner. Runs, in order, each headless:
#   1. Packages/Iter        swift test
#   2. Packages/IterUpdater swift test
#   3. the hosted Mac tests  scripts/test-mac.sh   (render copy com.dwjames.iter.render, in-memory store)
#   4. the iOS tests         scripts/test-ios.sh   (iOS 27.2 Simulator, headless)
#   scripts/test.sh [--no-package] [--no-updater] [--no-mac] [--no-ios]
# Flags skip a stage. Every stage runs even if an earlier one failed; the exit code is non-zero if any failed.
# EXIT STATUS: 0 only when every stage that ran passed, and at least one ran. A stage skipped by a flag is printed as SKIPPED in the
# summary; "ALL PASSED" is printed only when no stage was skipped. A run in which every stage is skipped checked nothing: it prints
# why and exits 2. Each stage's own status is trusted only as far as the stage's script is: see the EXIT STATUS lines in test-mac.sh and test-ios.sh.
# Environment: ITER_SCRATCH = SwiftPM scratch path for stages 1 and 2 (default: each package's .build).
set -uo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
PKG=1; UPD=1; MAC=1; IOS=1
for arg in "$@"; do
  case "$arg" in
    --no-package) PKG=0 ;;
    --no-updater) UPD=0 ;;
    --no-mac) MAC=0 ;;
    --no-ios) IOS=0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done
if [ $((PKG + UPD + MAC + IOS)) -eq 0 ]; then echo "Every stage is skipped by the flags, so nothing would be checked. Drop a --no-* flag." >&2; exit 2; fi
SCRATCH=(); [ -n "${ITER_SCRATCH:-}" ] && SCRATCH=(--scratch-path "$ITER_SCRATCH")
FAILED=(); SKIPPED=(); RESULTS=()
stage_done() { # name exit-status: records the stage in the summary and in FAILED
  if [ "$2" -eq 0 ]; then RESULTS+=("$1: PASSED"); else RESULTS+=("$1: FAILED (exit $2)"); FAILED+=("$1"); fi
}
stage_skipped() { RESULTS+=("$1: SKIPPED ($2)"); SKIPPED+=("$1"); } # name flag
swift_test() { # name dir
  echo "== $1 (swift test)"
  ( cd "$2" && swift test -j "$JOBS" ${SCRATCH[@]+"${SCRATCH[@]}"} 2>&1 | grep -E "Test run with|error:|failed|recorded an issue"; exit "${PIPESTATUS[0]}" )
  stage_done "$1" $?
}
if [ "$PKG" = 1 ]; then swift_test "Packages/Iter" Packages/Iter; else stage_skipped "Packages/Iter" --no-package; fi
if [ "$UPD" = 1 ]; then swift_test "Packages/IterUpdater" Packages/IterUpdater; else stage_skipped "Packages/IterUpdater" --no-updater; fi
if [ "$MAC" = 1 ]; then echo "== Mac hosted tests"; "$ROOT/scripts/test-mac.sh"; stage_done "Mac hosted tests" $?; else stage_skipped "Mac hosted tests" --no-mac; fi
if [ "$IOS" = 1 ]; then echo "== iOS tests"; ITER_IOS_SKIP_PACKAGE=1 "$ROOT/scripts/test-ios.sh"; stage_done "iOS tests" $?; else stage_skipped "iOS tests" --no-ios; fi
echo "== summary"; printf '  %s\n' "${RESULTS[@]}"
if [ "${#FAILED[@]}" -gt 0 ]; then echo "FAILED: ${FAILED[*]}"; exit 1; fi
if [ "${#SKIPPED[@]}" -gt 0 ]; then echo "PASSED, but not everything ran. SKIPPED: ${SKIPPED[*]}"; exit 0; fi
echo "ALL PASSED"
