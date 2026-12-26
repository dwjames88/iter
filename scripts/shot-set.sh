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
# build counts as one failure and that platform's shots are not attempted (they would use a stale app). A name filter that
# matches no shot counts as one failure ("nothing was shot"), never "0 failed". The closing count is the shots this run wrote, not
# the PNGs found in the folder.
# The key screens (BUILD-PLAN, "The key screens and the switches that render them") are the shots named key-...:
#   scripts/shot-set.sh build/phase1 all key-            all of them: the six K screens on the iPhone 17 Pro (iOS 26.5), the iPad and the Mac, light and dark
#   scripts/shot-set.sh build/phase1 ios key-k5          the trip day timeline on both iOS devices
#   scripts/shot-set.sh build/phase1 ios key-trip-montana
# They use $SAMPLE (-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new); Go (K6) has no
# $SAMPLE, its sample carries its own clock. The Montana shots (key-trip-montana, key-summary, key-vehicle, key-summary-mac) use
# -IterNow 2027-06-12T07:30:00-06:00 -IterSeedTrip montana -IterShell new. A shot whose switch does not exist in this tree yet
# (-IterPanel summary or vehicle) is SKIPPED with its reason printed: it is not taken, not a failure, and the closing line counts it apart.
# Only one simulator is up at a time: when a shot needs another device than the one before it, the rig's own device is shut down first
# (scripts/shot-ios.sh --shutdown), and the last one is left up for the caller (xcrun simctl shutdown all). The Mac render and the iOS
# build happen once, before the first shot of their platform that the filter wants, not when the filter wants none.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
OUT="${1:?usage: scripts/shot-set.sh <output folder> [mac|ios|all] [name filter]}"
WHICH="${2:-all}"; FILTER="${3:-}"
mkdir -p "$OUT"
FAILS=0; WROTE=0; SKIPPED=0; MAC_OK=1; IOS_OK=1; MAC_PREPARED=0; IOS_PREPARED=0; LAST_DEVICE=""
YOS="37.75,-119.59"
Q="waterfalls in Yosemite"
SAMPLE=(-IterNow 2026-12-07T18:20:00-07:00 -IterLocation 38.5733,-109.5498 -IterSeedTrip YES -IterShell new)
MONTANA=(-IterNow 2027-06-12T07:30:00-06:00 -IterSeedTrip montana -IterShell new)
QC="viewpoints near Canyonlands"

want() { [ -z "$FILTER" ] || case "$1" in *"$FILTER"*) return 0 ;; *) return 1 ;; esac; }
# The new interface is the app's default (26 Dec). A row below that names no -IterShell is an OLD-shell row (it uses -IterSection, -IterTab, -IterOpenPlace,
# -IterSettings ...): it is launched with `-IterShell old` so it keeps shooting what it always shot. A row that names -IterShell (SAMPLE, MONTANA, k6) is left as written.
shell_given() { local a; for a in "$@"; do [ "$a" = -IterShell ] && return 0; done; return 1; }
# The panel values -IterPanel knows in this tree (PanelState): a shot that needs one that is not there yet is skipped, not failed.
panel_exists() { awk '/enum PanelState/{f=1} f{print} f&&/}/{exit}' Packages/Iter/Sources/IterFeatures/App/AppRoute.swift | grep -qw "$1"; }
montana_exists() { grep -q 'switchValue = "montana"' Packages/Iter/Sources/IterFeatures/Sample/MontanaSample.swift 2>/dev/null; }
skip() { # name look reason: a wanted shot that cannot be taken yet. Not taken, not a failure.
  want "$1-$2" || return 0
  SKIPPED=$((SKIPPED + 1)); echo "skipped (not taken): $1-$2: $3"
}
# Once, before the first Mac shot the filter wants: the render copy.
prepare_mac() {
  [ "$MAC_PREPARED" = 1 ] && return 0; MAC_PREPARED=1
  local out rc; out="$(scripts/render.sh 2>&1)"; rc=$?
  echo "$out" | tail -1
  if [ "$rc" -ne 0 ]; then MAC_OK=0; FAILS=$((FAILS + 1)); echo "FAILED: scripts/render.sh exited $rc; no Mac shot is taken from a stale app"; fi
}
# Once, before the first iOS shot the filter wants: the app build, with no simulator booted for it.
prepare_ios() {
  [ "$IOS_PREPARED" = 1 ] && return 0; IOS_PREPARED=1
  if scripts/shot-ios.sh --build-only iphone light "$OUT/.build.png" > /dev/null; then :
  else IOS_OK=0; FAILS=$((FAILS + 1)); echo "FAILED: the iOS app build (scripts/shot-ios.sh --build-only) did not succeed; no iOS shot is taken from a stale app"; fi
}
mac() { # name look switches...
  local name="$1" look="$2"; shift 2
  want "$name-$look" || return 0
  prepare_mac
  [ "$MAC_OK" = 1 ] || { echo "not shot: $name-$look (the Mac render failed above)"; return 0; }
  local pin=(); shell_given "$@" || pin=(-IterShell old)
  local out rc; out="$(scripts/shot-mac.sh --no-build "--$look" --settle 6 "$OUT/$name-$look.png" -- ${pin[@]+"${pin[@]}"} "$@" 2>&1)"; rc=$?
  echo "$out" | tail -1 | cut -c1-220; if [ $rc -eq 0 ]; then WROTE=$((WROTE + 1)); else FAILS=$((FAILS + 1)); fi
}
ios() { # name kind look switches...
  local name="$1" kind="$2" look="$3"; shift 3
  want "$name-$look" || return 0
  prepare_ios
  [ "$IOS_OK" = 1 ] || { echo "not shot: $name-$look (the iOS build failed above)"; return 0; }
  # One device at a time: the rig's own device of the shot before is shut down when this shot is on another (kind or runtime).
  local device="$kind:${ITER_SHOT_RUNTIME:-}"
  if [ -n "$LAST_DEVICE" ] && [ "$device" != "$LAST_DEVICE" ]; then scripts/shot-ios.sh --shutdown > /dev/null; fi
  LAST_DEVICE="$device"
  local pin=(); shell_given "$@" || pin=(-IterShell old)
  local out rc; out="$(scripts/shot-ios.sh --no-build --settle 8 "$kind" "$look" "$OUT/$name-$look.png" ${pin[@]+"${pin[@]}"} "$@" 2>&1)"; rc=$?
  echo "$out" | tail -1 | cut -c1-220; if [ $rc -eq 0 ]; then WROTE=$((WROTE + 1)); else FAILS=$((FAILS + 1)); fi
}

if [ "$WHICH" = mac ] || [ "$WHICH" = all ]; then
  mac mac-find-results      light -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q"
  mac mac-find-results      dark  -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q"
  mac mac-find-place-card   light -IterSeedTrip YES -IterLocation $YOS -IterFindQuery "$Q" -IterFindSelect first
  mac mac-trip              light -IterSeedTrip YES -IterSection trip
  mac mac-trip              dark  -IterSeedTrip YES -IterSection trip
  mac mac-all-trips         light -IterSeedTrip YES -IterSection trips
  mac mac-saved-places      light -IterSeedTrip YES -IterSection places
  mac mac-place-page        light -IterSeedTrip YES -IterOpenPlace first
  # The key screens on the Mac window (the Mac has no sheet detents; the trip's inspector is -IterInspector YES).
  for look in light dark; do
    mac key-k1-mac $look "${SAMPLE[@]}" -IterPanel home
    mac key-k2-mac $look "${SAMPLE[@]}" -IterPanel suggest -IterFindQuery arch
    mac key-k3-mac $look "${SAMPLE[@]}" -IterPanel results -IterFindQuery "$QC"
    mac key-k4-mac $look "${SAMPLE[@]}" -IterPanel place -IterFindQuery "$QC" -IterFindSelect saved
    mac key-k5-mac $look "${SAMPLE[@]}" -IterPanel trip -IterInspector YES
  done
  # The Montana road sample (SAMPLE-DATA section 6, frames 15 to 20).
  if panel_exists summary && montana_exists; then mac key-summary-mac light "${MONTANA[@]}" -IterPanel summary
  else skip key-summary-mac light "-IterPanel summary is not in this tree (PanelState has no 'summary')"; fi
fi
if [ "$WHICH" = ios ] || [ "$WHICH" = all ]; then
  # The app is built once (Debug, simulator) by prepare_ios, before the first iOS shot the filter wants; the shots reuse it.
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

  # The key screens K1 to K6 and the Montana road sample, on the iPhone 17 Pro (iOS 26.5) and then the iPad (iPad Pro 13-inch, iOS 26.5).
  export ITER_SHOT_RUNTIME="iOS 26.5"
  for look in light dark; do
    for detent in small medium large; do ios key-k1-$detent-iphone17pro iphone $look "${SAMPLE[@]}" -IterPanel home -IterSheetDetent $detent; done
    ios key-k2-iphone17pro iphone $look "${SAMPLE[@]}" -IterPanel suggest -IterFindQuery arch
    ios key-k3-iphone17pro iphone $look "${SAMPLE[@]}" -IterPanel results -IterFindQuery "$QC"
    ios key-k4-iphone17pro iphone $look "${SAMPLE[@]}" -IterPanel place -IterFindQuery "$QC" -IterFindSelect saved -IterSheetDetent large
    ios key-k5-iphone17pro iphone $look "${SAMPLE[@]}" -IterPanel trip -IterSheetDetent large
    # K6 has no $SAMPLE: the Go sample carries its own clock. scripts/shot-ios.sh sets the simulator's location to its "here" for a Go shot.
    for detent in small medium; do ios key-k6-$detent-iphone17pro iphone $look -IterShell new -IterPanel go -IterGoSample leaveSoon -IterSheetDetent $detent; done
    if montana_exists; then ios key-trip-montana iphone $look "${MONTANA[@]}" -IterPanel trip -IterSheetDetent large
    else skip key-trip-montana $look "-IterSeedTrip montana is not in this tree"; fi
    if panel_exists summary && montana_exists; then ios key-summary iphone $look "${MONTANA[@]}" -IterPanel summary -IterSheetDetent large
    else skip key-summary $look "-IterPanel summary is not in this tree (PanelState has no 'summary')"; fi
    if panel_exists vehicle && montana_exists; then ios key-vehicle iphone $look "${MONTANA[@]}" -IterPanel vehicle -IterSheetDetent large
    else skip key-vehicle $look "-IterPanel vehicle is not in this tree (PanelState has no 'vehicle')"; fi
  done
  unset ITER_SHOT_RUNTIME
  for look in light dark; do
    ios key-k1-ipad ipad $look "${SAMPLE[@]}" -IterPanel home
    ios key-k2-ipad ipad $look "${SAMPLE[@]}" -IterPanel suggest -IterFindQuery arch
    ios key-k3-ipad ipad $look "${SAMPLE[@]}" -IterPanel results -IterFindQuery "$QC"
    ios key-k4-ipad ipad $look "${SAMPLE[@]}" -IterPanel place -IterFindQuery "$QC" -IterFindSelect saved -IterSheetDetent large
    ios key-k5-ipad ipad $look "${SAMPLE[@]}" -IterPanel trip -IterInspector YES
  done
fi
if [ "$WROTE" -eq 0 ] && [ "$FAILS" -eq 0 ]; then
  FAILS=1; echo "FAILED: no shot was taken ($WHICH${FILTER:+, name filter \"$FILTER\"} matched none of the shots in this script that can be taken now; $SKIPPED skipped)"
fi
echo "done: $WROTE PNGs written to $OUT by this run, $SKIPPED skipped (not taken), $FAILS failed"
exit "$FAILS"
