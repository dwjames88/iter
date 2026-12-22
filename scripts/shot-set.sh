#!/bin/bash
# The before/after screenshot set: every screen the redesign is judged on, in one command, from the current tree.
#   scripts/shot-set.sh docs/redesign/baseline            all of it (Mac, then iPhone and iPad)
#   scripts/shot-set.sh build/after mac                   only the Mac window shots
#   scripts/shot-set.sh build/after ios                   only the iPhone and iPad shots
#   scripts/shot-set.sh build/after mac find-results      only shots whose name contains "find-results"
# Each shot is one scripts/shot-mac.sh or scripts/shot-ios.sh call (see them for how and what they guarantee). The list below is
# the definition of the set: change a switch here and both the before and the after change with it.
# Sample data, in-memory store, fixed place near Yosemite (37.75,-119.59) for Find and the sample trip's own coordinates otherwise.
# Names: <platform>-<screen>-<light|dark>.png ("iphone17pro-" = the phone-shaped iPhone 17 Pro on iOS 26.5; "iphone-" = the iOS 27.2 iPhone Duo). Failed shots are reported and the run goes on; the exit code is the number of failures.
# EXIT STATUS: 0 only when at least one shot was taken and none failed; otherwise the number of failures. A failed Mac render or iOS
# warm-up build counts as one failure and that platform's shots are not attempted (they would use a stale app). A name filter that
# matches no shot counts as one failure ("nothing was shot"), never "0 failed". The closing count is the shots this run wrote, not
# the PNGs found in the folder.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="${1:?usage: scripts/shot-set.sh <output folder> [mac|ios|all] [name filter]}"
WHICH="${2:-all}"; FILTER="${3:-}"
mkdir -p "$OUT"
FAILS=0; WROTE=0; MAC_OK=1; IOS_OK=1
YOS="37.75,-119.59"
Q="waterfalls in Yosemite"

want() { [ -z "$FILTER" ] || case "$1" in *"$FILTER"*) return 0 ;; *) return 1 ;; esac; }
mac() { # name look switches...
  local name="$1" look="$2"; shift 2
  want "$name-$look" || return 0
  [ "$MAC_OK" = 1 ] || { echo "not shot: $name-$look (the Mac render failed above)"; return 0; }
  local out rc; out="$(scripts/shot-mac.sh --no-build "--$look" --settle 6 "$OUT/$name-$look.png" -- "$@" 2>&1)"; rc=$?
  echo "$out" | tail -1 | cut -c1-220; if [ $rc -eq 0 ]; then WROTE=$((WROTE + 1)); else FAILS=$((FAILS + 1)); fi
}
ios() { # name kind look switches...
  local name="$1" kind="$2" look="$3"; shift 3
  want "$name-$look" || return 0
  [ "$IOS_OK" = 1 ] || { echo "not shot: $name-$look (the iOS build or warm-up failed above)"; return 0; }
  local out rc; out="$(scripts/shot-ios.sh --no-build --settle 8 "$kind" "$look" "$OUT/$name-$look.png" "$@" 2>&1)"; rc=$?
  echo "$out" | tail -1 | cut -c1-220; if [ $rc -eq 0 ]; then WROTE=$((WROTE + 1)); else FAILS=$((FAILS + 1)); fi
}

if [ "$WHICH" = mac ] || [ "$WHICH" = all ]; then
  RENDER_OUT="$(scripts/render.sh 2>&1)"; RENDER_RC=$?
  echo "$RENDER_OUT" | tail -1
  if [ "$RENDER_RC" -ne 0 ]; then MAC_OK=0; FAILS=$((FAILS + 1)); echo "FAILED: scripts/render.sh exited $RENDER_RC; no Mac shot is taken from a stale app"; fi
  mac mac-find-results      light -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q"
  mac mac-find-results      dark  -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q"
  mac mac-find-place-card   light -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q" -IterFindSelect first
  mac mac-trip              light -IterSeedTrip YES -IterSection trip
  mac mac-trip              dark  -IterSeedTrip YES -IterSection trip
  mac mac-all-trips         light -IterSeedTrip YES -IterSection trips
  mac mac-saved-places      light -IterSeedTrip YES -IterSection places
  mac mac-place-page        light -IterSeedTrip YES -IterOpenPlace first
fi
if [ "$WHICH" = ios ] || [ "$WHICH" = all ]; then
  # Build once (Debug, simulator); the shots below reuse it.
  if scripts/shot-ios.sh iphone light "$OUT/.warmup.png" -IterTab find > /dev/null; then rm -f "$OUT/.warmup.png"
  else IOS_OK=0; FAILS=$((FAILS + 1)); echo "FAILED: the iOS warm-up shot (it builds the app) did not succeed; no iOS shot is taken from a stale app"; fi
  ios iphone-find-results     iphone light -IterLocation $YOS -IterTab find -IterSheetDetent half -IterFindQuery "$Q"
  ios iphone-find-results     iphone dark  -IterLocation $YOS -IterTab find -IterSheetDetent half -IterFindQuery "$Q"
  ios iphone-place-card       iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent half -IterFindSelect saved
  ios iphone-trip-builder     iphone light -IterSeedTrip YES -IterSection trip
  ios iphone-trip-builder     iphone dark  -IterSeedTrip YES -IterSection trip
  ios iphone-go-running       iphone light -IterSeedTrip YES -IterTab go -IterGoSampleRun YES
  ios iphone-settings         iphone light -IterSettings root
  ios iphone-sheet-peek       iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent peek
  ios iphone-sheet-half       iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent half
  ios iphone-sheet-full       iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent full
  # The same screens on a phone-shaped device (iPhone 17 Pro, iOS 26.5): the Duo above is a two-display device, not a phone.
  export ITER_SHOT_RUNTIME="iOS 26.5"
  ios iphone17pro-find-results iphone light -IterLocation $YOS -IterTab find -IterSheetDetent half -IterFindQuery "$Q"
  ios iphone17pro-find-results iphone dark  -IterLocation $YOS -IterTab find -IterSheetDetent half -IterFindQuery "$Q"
  ios iphone17pro-place-card   iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent half -IterFindSelect saved
  ios iphone17pro-trip-builder iphone light -IterSeedTrip YES -IterSection trip
  ios iphone17pro-trip-builder iphone dark  -IterSeedTrip YES -IterSection trip
  ios iphone17pro-go-running   iphone light -IterSeedTrip YES -IterTab go -IterGoSampleRun YES
  ios iphone17pro-sheet-peek   iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent peek
  ios iphone17pro-sheet-half   iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent half
  ios iphone17pro-sheet-full   iphone light -IterSeedTrip YES -IterTab find -IterSheetDetent full
  unset ITER_SHOT_RUNTIME
  ios ipad-trip               ipad   light -IterSeedTrip YES -IterSection trip
  ios ipad-find               ipad   light -IterLocation $YOS -IterSection find -IterFindQuery "$Q"
fi
if [ "$WROTE" -eq 0 ] && [ "$FAILS" -eq 0 ]; then
  FAILS=1; echo "FAILED: no shot was taken ($WHICH${FILTER:+, name filter \"$FILTER\"} matched none of the shots in this script)"
fi
echo "done: $WROTE PNGs written to $OUT by this run, $FAILS failed"
exit "$FAILS"
