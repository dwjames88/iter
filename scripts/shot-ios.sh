#!/bin/bash
# One command: a PNG of the iPhone or iPad app on a headless Simulator, with Liquid Glass and map annotations drawn.
#   scripts/shot-ios.sh <iphone|ipad> <light|dark> <out.png> [app launch switches...]
#   scripts/shot-ios.sh iphone light build/shots/find.png -IterTab find -IterSheetDetent half -IterFindQuery "waterfalls in Yosemite"
#   scripts/shot-ios.sh ipad dark build/shots/trip.png -IterSection trip -IterSeedTrip YES
#   scripts/shot-ios.sh --cleanup          shut down and delete the rig's own simulators ("Iter Shots *")
#   scripts/shot-ios.sh --shutdown         shut down the rig's own simulators ("Iter Shots *") that are up; no other device is touched
#   scripts/shot-ios.sh --build-only [--release] iphone light x.png   build the app (when a source is newer) and stop: no simulator is created or booted
# Options (before the kind): --release (a Release build in build/DD-ios-release, rig compiled in), --no-build (use the existing build),
#   --wait-for TEXT (wait for a log line containing TEXT instead of "content ready"; it is printed), --no-shot (take no screenshot, the
#   output path is ignored: used by scripts/bench-pins.sh), --settle SECONDS (wait after "content ready", default 6; map tiles may need more),
#   --timeout SECONDS (default 90 for the app to say ready),
#   --text-size SIZE (the simulator's preferred content size: extra-small, small, medium, large [the default], extra-large,
#   extra-extra-large, extra-extra-extra-large, accessibility-medium, accessibility-large, accessibility-extra-large,
#   accessibility-extra-extra-large, accessibility-extra-extra-extra-large; `xcrun simctl ui <udid> content_size`),
#   --increase-contrast (Increase Contrast on; `xcrun simctl ui <udid> increase_contrast enabled`).
#   When the script ends, for any reason (a failure, Ctrl-C, --no-shot), the simulator goes back to light, text size large and
#   Increase Contrast off, so the next person to use "Iter Shots *" does not inherit a setting. Each run sets all three itself
#   before it launches, so a run that was killed hard cannot leak one into the next shot.
#
# What it does:
#  1. Pins Xcode 27.2 (DEVELOPER_DIR, overridable). Builds the Debug "Iter iOS" app for the simulator SDK unless the build is
#     newer than every source (xcodegen + xcodebuild, derived data build/DerivedData-iOS; ITER_SHOT_DD overrides).
#  2. Creates or reuses its OWN simulator by name ("Iter Shots iPhone 27.2", "Iter Shots iPad 26.5") and boots it. Simulator.app is
#     never opened, so no window shows. Other simulators are never touched: if another one is up (any state but Shutdown, Shutting Down
#     or Creating) the script names it and exits 2 before it boots or builds anything (the lane allows one device at a time). The simulator
#     stays booted for the next run; the caller runs `xcrun simctl shutdown all` (or `scripts/shot-ios.sh --shutdown`) before another
#     script boots a different device.
#     - iphone: the iOS 27.2 runtime, whose only device type is "iPhone Duo" (a two-display device: the tab bar draws as a vertical
#       capsule on the trailing edge). ITER_SHOT_RUNTIME="iOS 26.5" gives an iPhone 17 Pro instead (the documented fallback).
#     - ipad: the iOS 27.2 runtime has NO iPad device type, so it uses iOS 26.5 and an iPad Pro 13-inch (M5).
#       The iOS 27.0 runtime is never used (it crash-loops the system poster service).
#  3. Sets the appearance (simctl ui), installs the app, and launches it with
#       -IterInMemoryStore YES -IterSampleDataEnabled YES -IterFirstRun NO -IterLocation 38.39,-109.87
#     plus your switches (a switch you pass replaces the default). -IterLocation is always present: a launch without it, and
#     without sample data, raises the system location alert, which survives relaunches.
#  4. Waits for the app's "iter-launch: content-ready" line (Rig/Shared/LaunchTimer.swift), then the settle time, then runs
#       xcrun simctl io <udid> screenshot --display=1 <out.png>
#     (--display=1 is required on the two-display iPhone Duo; the screenshot command fails without it.)
# Shots the owner reads (DESIGN R10-9; added by the rig, wave 3). Before the app launches the script sets, and on every way out clears:
#  - the status bar's clock: `xcrun simctl status_bar <udid> override --time HH:MM` (24-hour), from the -IterNow switch: the instant as the
#    wall clock of the app's time zone (below). The simulator draws it in ITS time format, which follows this Mac's: 18:20 on a Mac set to
#    24-hour (this one), measured; "6:20 PM" is read as 06:20 (the PM is dropped) and an ISO date string is refused, so the script sends
#    neither. The app's own times read 12-hour (-IterClock 12). No -IterNow, no override: the shot shows the host's clock.
#  - the app's time zone: SIMCTL_CHILD_TZ=America/Denver on `simctl launch` (the sample's Mountain time; ITER_SHOT_TZ overrides), so a
#    Results row and a drive's times read the sample's zone and not a foreign one. The simulator's own zone is not touched.
#  - for a Go shot (-IterPanel go, -IterTab go or -IterGoSample): location granted to the app and the simulator's location set to the
#    sample's "here" (38.5742,-109.5486, GoSample.leaveSoon; ITER_SHOT_LOCATION overrides), so the puck shows. Both are reset afterwards.
#  - -IterClock 12 unless you pass -IterClock (a 12-hour clock whatever this Mac's Time Format is).
# Run one at a time per kind: a simulator runs one instance of the app here.
# EXIT STATUS: 0 only when the picture was actually taken from an app that said it was ready: a failed build stops the run before any
# shot (a stale app is never shot); a content-ready line that carries "timeout=" (the app prints it when ITS OWN 25 s wait for the
# screen timed out) is a failure, not a ready; the app must still be running when the settle wait ends and again after the screenshot
# (an app that quit or crashed in between fails the run and the picture is removed: the simulator would show its home screen); and the
# PNG must exist, be non-empty and not be a single flat colour (it cannot tell a wrong screen, a lock screen or a half-drawn window from
# a right one: look at the picture). With --no-shot or --wait-for the status is 0 once the awaited line appeared and the app is still up.
# The iOS app has no quit switch (-IterSmokeQuitAfter is the Mac's). To see the liveness check fail, run the shot with a long --settle and
# `xcrun simctl terminate <udid> com.dwjames.iter.ios` from another shell part-way through (docs/redesign/RIG.md, "Proving the liveness check").
set -uo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. "$ROOT/scripts/rig-lines.sh"
. "$ROOT/scripts/rig-sim.sh"   # sim_lock_guard (RULES-W1 rule I) and rig_one_device_guard
sim_lock_guard   # RULES-W1 rule I, once, before every mode (--cleanup, --shutdown, --build-only and a shot): this script exists to drive a device, so none of it runs without the lock
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
BUNDLE_ID="com.dwjames.iter.ios"
DD="${ITER_SHOT_DD:-$ROOT/build/DerivedData-iOS}"
BUILD=1; BUILD_ONLY=0; SETTLE="${ITER_SHOT_SETTLE:-6}"; TIMEOUT=90; RELEASE=0; WAITFOR=""; SHOT=1; TEXT_SIZE=large; CONTRAST=disabled
UDID=""; UI_TOUCHED=0; STATUS_TOUCHED=0; LOCATION_TOUCHED=0

if [ "${1:-}" = "--cleanup" ]; then
  xcrun simctl list devices -j | python3 -c '
import json, sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    for d in ds:
        if d["name"].startswith("Iter Shots "): print(d["udid"], d["name"])' | while read -r udid name; do
    echo "deleting $name ($udid)"; xcrun simctl shutdown "$udid" 2>/dev/null; xcrun simctl delete "$udid"
  done
  exit 0
fi
if [ "${1:-}" = "--shutdown" ]; then   # shuts down the rig's own simulators that are up, and no other one
  xcrun simctl list devices -j | python3 -c '
import json, sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    for d in ds:
        if d["name"].startswith("Iter Shots ") and d["state"] not in ("Shutdown", "Creating"): print(d["udid"], d["name"])' | while read -r udid name; do
    echo "shutting down $name ($udid)"; xcrun simctl shutdown "$udid" 2>/dev/null
  done
  exit 0
fi
# Back to the simulator's defaults on every way out (exit 1 included). Skipped until this run has changed something.
restore_ui() {
  [ -n "$UDID" ] || return 0
  if [ "$STATUS_TOUCHED" = 1 ]; then xcrun simctl status_bar "$UDID" clear >/dev/null 2>&1; fi
  if [ "$LOCATION_TOUCHED" = 1 ]; then
    xcrun simctl location "$UDID" clear >/dev/null 2>&1
    xcrun simctl privacy "$UDID" reset location "$BUNDLE_ID" >/dev/null 2>&1
  fi
  [ "$UI_TOUCHED" = 1 ] || return 0
  xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1
  xcrun simctl ui "$UDID" content_size large >/dev/null 2>&1
  xcrun simctl ui "$UDID" increase_contrast disabled >/dev/null 2>&1
  return 0
}
trap restore_ui EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) BUILD=0 ;;
    --build-only) BUILD_ONLY=1 ;;
    --release) RELEASE=1 ;;
    --wait-for) WAITFOR="${2:?--wait-for needs text}"; shift ;;
    --no-shot) SHOT=0 ;;
    --settle) SETTLE="${2:?--settle needs seconds}"; shift ;;
    --timeout) TIMEOUT="${2:?--timeout needs seconds}"; shift ;;
    --text-size) TEXT_SIZE="${2:?--text-size needs a size, for example accessibility-extra-extra-extra-large}"; shift ;;
    --increase-contrast) CONTRAST=enabled ;;
    *) break ;;
  esac
  shift
done
KIND="${1:-}"; LOOK="${2:-}"; OUT="${3:-}"
case "$KIND" in iphone|ipad) ;; *) echo "usage: scripts/shot-ios.sh [--no-build] [--settle S] [--text-size SIZE] [--increase-contrast] <iphone|ipad> <light|dark> <out.png> [launch switches...]" >&2; exit 2 ;; esac
case "$TEXT_SIZE" in extra-small|small|medium|large|extra-large|extra-extra-large|extra-extra-extra-large|accessibility-medium|accessibility-large|accessibility-extra-large|accessibility-extra-extra-large|accessibility-extra-extra-extra-large) ;;
  *) echo "--text-size \"$TEXT_SIZE\" is not a content size (see the list at the top of this script)" >&2; exit 2 ;; esac
case "$LOOK" in light|dark) ;; *) echo "second argument must be light or dark" >&2; exit 2 ;; esac
[ -n "$OUT" ] || { echo "third argument is the output PNG path" >&2; exit 2; }
shift 3
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
mkdir -p "$(dirname "$OUT")"

# --- the app's launch switches: defaults, then yours (a switch you pass replaces the default) ----------------------------
passed() { local want="$1" a; shift; for a in "$@"; do [ "$a" = "$want" ] && return 0; done; return 1; }
ARGS=()
passed -IterInMemoryStore "$@" || ARGS+=(-IterInMemoryStore YES)
passed -IterSampleDataEnabled "$@" || ARGS+=(-IterSampleDataEnabled YES)
passed -IterFirstRun "$@" || ARGS+=(-IterFirstRun NO)
passed -IterLocation "$@" || ARGS+=(-IterLocation 38.39,-109.87)
passed -IterClock "$@" || ARGS+=(-IterClock 12)   # a 12-hour clock whatever this Mac's Time Format is (the owner reads shots)
ARGS+=("$@")
# The value of a switch in the final arguments (the last one wins, as LaunchOptions reads the first; they never repeat here).
arg_value() { local want="$1" i; for ((i = 0; i < ${#ARGS[@]} - 1; i++)); do [ "${ARGS[$i]}" = "$want" ] && { printf '%s' "${ARGS[$((i + 1))]}"; return 0; }; done; return 1; }
SHOT_TZ="${ITER_SHOT_TZ:-America/Denver}"
# The status bar's time: the -IterNow instant as the app's wall clock, HH:MM, 24-hour. Empty when the launch has no -IterNow.
status_time() {
  local now; now="$(arg_value -IterNow)" || return 0
  /usr/bin/python3 -I - "$now" "$SHOT_TZ" <<'PY'
import sys
from datetime import datetime, timezone
from zoneinfo import ZoneInfo
text, zone = sys.argv[1], sys.argv[2]
try:
    when = datetime.fromisoformat(text.replace("Z", "+00:00") if text.endswith("Z") else text)
except ValueError:
    print("-IterNow %r is not an ISO 8601 instant; the status bar keeps the host's clock" % text, file=sys.stderr); sys.exit(0)
if when.tzinfo is None: when = when.replace(tzinfo=timezone.utc)
local = when.astimezone(ZoneInfo(zone))
if local.utcoffset() != when.utcoffset():
    print("note: -IterNow carries offset %s; the app's zone %s reads it as %s (the status bar shows that)" % (when.strftime("%z"), zone, local.strftime("%H:%M %z")), file=sys.stderr)
print(local.strftime("%H:%M"))
PY
}
# A Go shot needs the simulator's location at the sample's "here" and the permission, or MapKit draws no puck.
is_go() {
  local i
  for ((i = 0; i < ${#ARGS[@]}; i++)); do
    case "${ARGS[$i]}" in -IterGoSample|-IterGoSampleRun) return 0 ;; esac
    case "${ARGS[$i]}:${ARGS[$((i + 1))]:-}" in -IterPanel:go|-IterPanel:Go|-IterTab:go|-IterTab:Go) return 0 ;; esac
  done
  return 1
}

# --- the app: build when a source is newer than the build, install, launch ---------------------------------------------
CONFIG=Debug; CONFIG_ARGS=()
if [ "$RELEASE" = 1 ]; then CONFIG=Release; DD="${ITER_SHOT_DD_RELEASE:-$ROOT/build/DD-ios-release}"; CONFIG_ARGS=(-configuration Release ITER_RIG_FLAGS=ITER_RIG); fi
APP="$DD/Build/Products/$CONFIG-iphonesimulator/Iter.app"
stale() {
  local built="$APP/Iter.debug.dylib"; [ -e "$built" ] || built="$APP/Iter"   # a Debug build keeps the code in the dylib
  [ -e "$built" ] || return 0
  [ -n "$(find iOS Rig Widgets Packages/Iter/Sources Packages/Iter/Package.swift project.yml project-ios.yml -type f -newer "$built" -print -quit 2>/dev/null)" ]
}
build_app() {
  command -v xcodegen >/dev/null || { echo "XcodeGen is needed (brew install xcodegen)" >&2; exit 1; }
  xcodegen generate --quiet || { echo "xcodegen failed; not shooting an old build" >&2; exit 1; }
  echo "building the iOS app ($CONFIG, simulator) ..."
  xcodebuild -project Iter.xcodeproj -scheme "Iter iOS" -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" ${CONFIG_ARGS[@]+"${CONFIG_ARGS[@]}"} -jobs "$JOBS" build -quiet 2>&1 \
    | { grep -E "error:" | grep -v "failed with exit code 0" | head -20 || true; }
  BUILD_RC=${PIPESTATUS[0]}
  [ "$BUILD_RC" -eq 0 ] || { echo "The iOS build failed (xcodebuild exit $BUILD_RC): not shooting an old build" >&2; exit 1; }
}
# --build-only: the build and nothing else (no simulator is created or booted); scripts/shot-set.sh uses it once per run.
if [ "$BUILD_ONLY" = 1 ]; then
  if [ "$BUILD" = 1 ] && stale; then build_app; else echo "the iOS app is up to date: $APP"; fi
  [ -x "$APP/Iter" ] || { echo "No built app at $APP" >&2; exit 1; }
  echo "built $APP"; exit 0
fi

# --- the simulator: this script's own, by name --------------------------------------------------------------------------
if [ "$KIND" = iphone ]; then RUNTIME_NAME="${ITER_SHOT_RUNTIME:-iOS 27.2}"; WANT_TYPE="${ITER_SHOT_TYPE:-}"; else RUNTIME_NAME="${ITER_SHOT_IPAD_RUNTIME:-iOS 26.5}"; WANT_TYPE="${ITER_SHOT_TYPE:-iPad Pro 13-inch (M5)}"; fi
RUNTIMES_JSON="$(xcrun simctl list runtimes -j)"
read -r RUNTIME_ID TYPE_ID TYPE_NAME < <(printf '%s' "$RUNTIMES_JSON" | python3 -c '
import json, sys
name, kind, want = sys.argv[1], sys.argv[2], sys.argv[3]
for r in json.load(sys.stdin)["runtimes"]:
    if r.get("name") != name or not r.get("isAvailable", True): continue
    types = r.get("supportedDeviceTypes", [])
    pick = None
    if want: pick = next((t for t in types if t["name"] == want), None)
    if pick is None and kind == "iphone": pick = next((t for t in types if t["name"] == "iPhone 17 Pro"), None) or (types[0] if types else None)
    if pick is None and kind == "ipad": pick = next((t for t in types if t["name"].startswith("iPad")), None)
    if pick: print(r["identifier"], pick["identifier"], pick["name"].replace(" ", "_"))
    break' "$RUNTIME_NAME" "$KIND" "$WANT_TYPE")
[ -n "${RUNTIME_ID:-}" ] && [ -n "${TYPE_ID:-}" ] || { echo "Runtime \"$RUNTIME_NAME\" is missing or has no $KIND device type (xcrun simctl list runtimes)" >&2; exit 1; }
case "$RUNTIME_ID" in *iOS-27-0*) echo "Refusing the iOS 27.0 runtime" >&2; exit 1 ;; esac
DEVICE="Iter Shots $([ "$KIND" = iphone ] && echo iPhone || echo iPad) ${RUNTIME_NAME#iOS }"
UDID="$(xcrun simctl list devices -j | python3 -c '
import json, sys
rid, name = sys.argv[1], sys.argv[2]
for d in json.load(sys.stdin)["devices"].get(rid, []):
    if d["name"] == name and d.get("isAvailable", True): print(d["udid"]); break' "$RUNTIME_ID" "$DEVICE")"
if [ -z "$UDID" ]; then
  UDID="$(xcrun simctl create "$DEVICE" "$TYPE_ID" "$RUNTIME_ID")" || { echo "Could not create $DEVICE" >&2; exit 1; }
  echo "created simulator $DEVICE ($UDID, ${TYPE_NAME//_/ } on $RUNTIME_NAME)"
fi
# One simulator at a time (the lane's rule): another device that is up stops the run here with exit 2, before this script boots or builds
# anything. It shuts nothing down; its own device stays booted for the next run, and the caller shuts it down before another script.
rig_one_device_guard "$UDID" || exit $?
STATE="$(xcrun simctl list devices -j | python3 -c '
import json, sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"] == sys.argv[1]: print(d["state"])' "$UDID")"
if [ "$STATE" != "Booted" ]; then xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1; fi
UI_TOUCHED=1
xcrun simctl ui "$UDID" appearance "$LOOK" >/dev/null 2>&1 || { echo "could not set the appearance on $UDID" >&2; exit 1; }
xcrun simctl ui "$UDID" content_size "$TEXT_SIZE" >/dev/null 2>&1 || { [ "$TEXT_SIZE" = large ] || { echo "could not set the text size $TEXT_SIZE on $UDID" >&2; exit 1; }; }
xcrun simctl ui "$UDID" increase_contrast "$CONTRAST" >/dev/null 2>&1 || { [ "$CONTRAST" = disabled ] || { echo "could not turn Increase Contrast on for $UDID" >&2; exit 1; }; }
# The sample's clock in the status bar and, for a Go shot, the sample's "here" with the permission (DESIGN R10-9). `restore_ui` clears both
# on every way out, a failure included.
STATUS_TIME="$(status_time)"
if [ -n "$STATUS_TIME" ]; then
  STATUS_TOUCHED=1
  xcrun simctl status_bar "$UDID" override --time "$STATUS_TIME" >/dev/null 2>&1 || { echo "could not set the status bar's time on $UDID" >&2; exit 1; }
fi
if is_go; then
  LOCATION_TOUCHED=1
  HERE="${ITER_SHOT_LOCATION:-38.5742,-109.5486}"
  xcrun simctl privacy "$UDID" grant location "$BUNDLE_ID" >/dev/null 2>&1 || { echo "could not grant the app location access on $UDID" >&2; exit 1; }
  xcrun simctl location "$UDID" set "$HERE" >/dev/null 2>&1 || { echo "could not set the simulator's location to $HERE" >&2; exit 1; }
fi

if [ "$BUILD" = 1 ] && stale; then build_app; fi
[ -x "$APP/Iter" ] || { echo "No built app at $APP" >&2; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
[ "$ID" = "$BUNDLE_ID" ] || { echo "Refusing: the built app is '$ID', not $BUNDLE_ID" >&2; exit 1; }
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
xcrun simctl install "$UDID" "$APP" || { echo "install failed" >&2; exit 1; }
LOG="$ROOT/build/shot-ios-$KIND.log"; mkdir -p "$ROOT/build"; : > "$LOG"
# SIMCTL_CHILD_TZ reaches the app as TZ: the sample's zone for the process, whatever zone the simulator is in. `simctl launch` prints "<bundle id>: <pid>".
LAUNCHED="$(SIMCTL_CHILD_TZ="$SHOT_TZ" xcrun simctl launch --terminate-running-process --stdout="$LOG" --stderr="$LOG" "$UDID" "$BUNDLE_ID" "${ARGS[@]}")" || { echo "launch failed" >&2; exit 1; }
APP_PID="$(printf '%s\n' "$LAUNCHED" | sed -n 's/^.*: \([0-9][0-9]*\)$/\1/p' | tail -1)"
# Is the app still running? The simulator's launchd lists it as `<pid> <status> UIKitApplication:<bundle id>[...]`; a crashed or quit app has
# no pid there (or no line). The pid `simctl launch` printed must be the listed one, so a relaunch by the system is not taken for the same run.
app_alive() {
  xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | awk -v pid="$APP_PID" -v label="UIKitApplication:$BUNDLE_ID" \
    '$1 ~ /^[0-9]+$/ && index($3, label) == 1 && (pid == "" || $1 == pid) { found = 1 } END { exit !found }'
}
READY=""
for _ in $(seq 1 $((TIMEOUT * 10))); do
  if [ -n "$WAITFOR" ]; then READY="$(grep -m1 -F "$WAITFOR" "$LOG" || true)"; else READY="$(grep -m1 '^iter-launch: content-ready' "$LOG" || true)"; fi
  # The app prints content-ready after its own 25 s wait too, with "timeout=25s" in the detail (Rig/iOS/IOSRig.swift): not a ready.
  if [ -z "$WAITFOR" ] && rig_ready_timed_out "$READY"; then echo "The app never reached the state asked for: its own wait timed out (it prints content-ready then too): $READY" >&2; exit 1; fi
  [ -n "$READY" ] && break
  sleep 0.1
done
[ -n "$READY" ] || { echo "The app was not ready after ${TIMEOUT}s; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
if [ "$SHOT" = 0 ]; then
  app_alive || { echo "The app said it was ready and was gone when this script looked (pid ${APP_PID:-unknown}): it quit or crashed; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
  echo "$READY"; xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1; exit 0
fi
sleep "$SETTLE"
app_alive || { echo "The app quit or crashed during the ${SETTLE}s settle wait (pid ${APP_PID:-unknown}); not shooting the home screen; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
rm -f "$OUT"   # a screenshot call that fails to write must not leave an older picture that would pass the check below
if ! xcrun simctl io "$UDID" screenshot --display=1 "$OUT" >/dev/null 2>"$LOG.shot"; then
  # A single-display device may not know --display=1.
  xcrun simctl io "$UDID" screenshot "$OUT" >/dev/null 2>>"$LOG.shot" || { cat "$LOG.shot" >&2; echo "screenshot failed" >&2; exit 1; }
fi
app_alive || { rm -f "$OUT"; echo "The app quit or crashed while the screenshot was taken (pid ${APP_PID:-unknown}); the picture is removed; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
# The picture must exist, hold pixels and not be one flat colour (the same check is in scripts/shot-mac.sh).
/usr/bin/python3 -I - "$OUT" <<'PY' || { echo "The screenshot is not a usable picture: $OUT" >&2; exit 1; }
import os, subprocess, sys, tempfile
path = sys.argv[1]
def bad(why): print(why, file=sys.stderr); sys.exit(1)
if not os.path.isfile(path): bad("no file was written")
if os.path.getsize(path) == 0: bad("the file is empty")
with tempfile.TemporaryDirectory() as d:
    bmp = os.path.join(d, "p.bmp")   # sips decodes the PNG to an uncompressed bitmap, which can be read without a PNG decoder
    r = subprocess.run(["/usr/bin/sips", "-s", "format", "bmp", path, "--out", bmp], capture_output=True, text=True)
    if r.returncode != 0 or not os.path.isfile(bmp): bad("sips cannot read it as a picture: " + (r.stderr or r.stdout).strip()[-200:])
    b = open(bmp, "rb").read()
if len(b) < 54 or b[:2] != b"BM": bad("sips wrote no bitmap")
off, w, h, bpp = int.from_bytes(b[10:14], "little"), int.from_bytes(b[18:22], "little"), abs(int.from_bytes(b[22:26], "little", signed=True)), int.from_bytes(b[28:30], "little")
if w < 1 or h < 1 or bpp not in (24, 32): bad("unexpected bitmap %dx%d at %d bits" % (w, h, bpp))
px, stride, colours = bpp // 8, (w * bpp // 8 + 3) // 4 * 4, set()
for y in range(0, h, 4):
    row = b[off + y * stride: off + y * stride + w * px]
    colours.update(row[i:i + px] for i in range(0, len(row), px))
    if len(colours) >= 8: break
if len(colours) < 8: bad("the picture is %s (%d distinct colour%s in %dx%d px)" % ("one flat colour" if len(colours) == 1 else "nearly flat", len(colours), "" if len(colours) == 1 else "s", w, h))
PY
DIM="$(sips -g pixelWidth -g pixelHeight "$OUT" | awk '/pixel/{printf "%s ", $2}')"
EXTRA=""; [ "$TEXT_SIZE" = large ] || EXTRA="$EXTRA, text $TEXT_SIZE"; [ "$CONTRAST" = disabled ] || EXTRA="$EXTRA, increase contrast"
echo "wrote $OUT ($DIM px, $(wc -c < "$OUT" | tr -d ' ') bytes) $KIND $LOOK$EXTRA on $DEVICE; ${READY#iter-launch: }"
