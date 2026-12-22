#!/bin/bash
# One command: a PNG of the iPhone or iPad app on a headless Simulator, with Liquid Glass and map annotations drawn.
#   scripts/shot-ios.sh <iphone|ipad> <light|dark> <out.png> [app launch switches...]
#   scripts/shot-ios.sh iphone light build/shots/find.png -IterTab find -IterSheetDetent half -IterFindQuery "waterfalls in Yosemite"
#   scripts/shot-ios.sh ipad dark build/shots/trip.png -IterSection trip -IterSeedTrip YES
#   scripts/shot-ios.sh --cleanup          shut down and delete the rig's own simulators ("Iter Shots *")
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
#     never opened, so no window shows. Other simulators are never touched. The simulator stays booted for the next run.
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
# Run one at a time per kind: a simulator runs one instance of the app here.
# EXIT STATUS: 0 only when the picture was actually taken from an app that said it was ready: a failed build stops the run before any
# shot (a stale app is never shot); a content-ready line that carries "timeout=" (the app prints it when ITS OWN 25 s wait for the
# screen timed out) is a failure, not a ready; and the PNG must exist, be non-empty and not be a single flat colour (it cannot tell a
# wrong screen, a lock screen or a half-drawn window from a right one: look at the picture). With --no-shot or --wait-for the
# status is 0 once the awaited line appeared.
set -uo pipefail
JOBS="${ITER_JOBS:-2}"; case "$JOBS" in ''|*[!0-9]*|0*) echo "ITER_JOBS must be a positive integer (got: $JOBS)" >&2; exit 2 ;; esac   # parallel compile jobs; see TESTING.md
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
BUNDLE_ID="com.dwjames.iter.ios"
DD="${ITER_SHOT_DD:-$ROOT/build/DerivedData-iOS}"
BUILD=1; SETTLE="${ITER_SHOT_SETTLE:-6}"; TIMEOUT=90; RELEASE=0; WAITFOR=""; SHOT=1; TEXT_SIZE=large; CONTRAST=disabled
UDID=""; UI_TOUCHED=0
# Back to the simulator's defaults on every way out (exit 1 included). Skipped until this run has changed something.
restore_ui() {
  [ "$UI_TOUCHED" = 1 ] && [ -n "$UDID" ] || return 0
  xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1
  xcrun simctl ui "$UDID" content_size large >/dev/null 2>&1
  xcrun simctl ui "$UDID" increase_contrast disabled >/dev/null 2>&1
  return 0
}
trap restore_ui EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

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
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) BUILD=0 ;;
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
ARGS+=("$@")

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

# --- the app: build when a source is newer than the build, install, launch ---------------------------------------------
CONFIG=Debug; CONFIG_ARGS=()
if [ "$RELEASE" = 1 ]; then CONFIG=Release; DD="${ITER_SHOT_DD_RELEASE:-$ROOT/build/DD-ios-release}"; CONFIG_ARGS=(-configuration Release ITER_RIG_FLAGS=ITER_RIG); fi
APP="$DD/Build/Products/$CONFIG-iphonesimulator/Iter.app"
stale() {
  local built="$APP/Iter.debug.dylib"; [ -e "$built" ] || built="$APP/Iter"   # a Debug build keeps the code in the dylib
  [ -e "$built" ] || return 0
  [ -n "$(find iOS Rig Widgets Packages/Iter/Sources Packages/Iter/Package.swift project.yml project-ios.yml -type f -newer "$built" -print -quit 2>/dev/null)" ]
}
if [ "$BUILD" = 1 ] && stale; then
  command -v xcodegen >/dev/null || { echo "XcodeGen is needed (brew install xcodegen)" >&2; exit 1; }
  xcodegen generate --quiet || { echo "xcodegen failed; not shooting an old build" >&2; exit 1; }
  echo "building the iOS app ($CONFIG, simulator) ..."
  xcodebuild -project Iter.xcodeproj -scheme "Iter iOS" -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" ${CONFIG_ARGS[@]+"${CONFIG_ARGS[@]}"} -jobs "$JOBS" build -quiet 2>&1 \
    | { grep -E "error:" | grep -v "failed with exit code 0" | head -20 || true; }
  BUILD_RC=${PIPESTATUS[0]}
  [ "$BUILD_RC" -eq 0 ] || { echo "The iOS build failed (xcodebuild exit $BUILD_RC): not shooting an old build" >&2; exit 1; }
fi
[ -x "$APP/Iter" ] || { echo "No built app at $APP" >&2; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
[ "$ID" = "$BUNDLE_ID" ] || { echo "Refusing: the built app is '$ID', not $BUNDLE_ID" >&2; exit 1; }
xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1
xcrun simctl install "$UDID" "$APP" || { echo "install failed" >&2; exit 1; }
LOG="$ROOT/build/shot-ios-$KIND.log"; mkdir -p "$ROOT/build"; : > "$LOG"
xcrun simctl launch --terminate-running-process --stdout="$LOG" --stderr="$LOG" "$UDID" "$BUNDLE_ID" "${ARGS[@]}" >/dev/null || { echo "launch failed" >&2; exit 1; }
READY=""
for _ in $(seq 1 $((TIMEOUT * 10))); do
  if [ -n "$WAITFOR" ]; then READY="$(grep -m1 -F "$WAITFOR" "$LOG" || true)"; else READY="$(grep -m1 '^iter-launch: content-ready' "$LOG" || true)"; fi
  # The app prints content-ready after its own 25 s wait too, with "timeout=25s" in the detail (Rig/iOS/IOSRig.swift): not a ready.
  if [ -z "$WAITFOR" ]; then case "$READY" in *" timeout="*) echo "The app never reached the state asked for: its own 25 s wait timed out (it prints content-ready then too): $READY" >&2; exit 1 ;; esac; fi
  [ -n "$READY" ] && break
  sleep 0.1
done
[ -n "$READY" ] || { echo "The app was not ready after ${TIMEOUT}s; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
if [ "$SHOT" = 0 ]; then echo "$READY"; xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1; exit 0; fi
sleep "$SETTLE"
rm -f "$OUT"   # a screenshot call that fails to write must not leave an older picture that would pass the check below
if ! xcrun simctl io "$UDID" screenshot --display=1 "$OUT" >/dev/null 2>"$LOG.shot"; then
  # A single-display device may not know --display=1.
  xcrun simctl io "$UDID" screenshot "$OUT" >/dev/null 2>>"$LOG.shot" || { cat "$LOG.shot" >&2; echo "screenshot failed" >&2; exit 1; }
fi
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
