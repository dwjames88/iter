#!/bin/bash
# A PNG of the Mac render copy's window (bundle id com.dwjames.iter.render ONLY), with Liquid Glass and map annotations drawn,
# taken without the window ever being visible on the desktop and without the app taking focus.
#   scripts/shot-mac.sh [options] OUT.png [-- <app launch switches>]
#   scripts/shot-mac.sh --dark build/shots/find-dark.png -- -IterSection find
#   scripts/shot-mac.sh build/shots/trip.png -- -IterSeedTrip YES -IterSection trip
# Options:
#   --light | --dark      the app's appearance, forced whatever the system's (default light)
#   --size WxH            window content size in points (default 1280x820; the PNG is 2x that on this Retina display)
#   --settle SECONDS      wait after "content ready" before capturing, for map tiles and animations (default 4)
#   --release             use the Release render copy (build/render-release/Iter.app, derived data build/DD-render-release)
#   --no-build            use the existing build
#   --timeout SECONDS     give up if the window is not ready by then (default 60)
# Always passes -IterInMemoryStore YES -IterSampleDataEnabled YES, -IterLocation 38.39,-109.87 and -IterClock 12 (each unless you pass your
# own) and starts the render copy with TZ=America/Denver in its environment (ITER_SHOT_TZ overrides), so the app reads the sample's Mountain
# time whatever zone this Mac is in (DESIGN R10-9; `open --env`, which a Cocoa process honours: NSTimeZone.systemTimeZone follows TZ). A
# 12-hour clock is the app's own override; this Mac's Time Format and appearance are never touched.
#
# How it works (details and limits in docs/redesign/RIG.md):
#  1. The app is launched with `open -g -n` (background, new instance): it is never activated or fronted. Not hidden (`-j`):
#     MapKit never loads tiles in a map created while its app is hidden.
#  2. The debug switch -IterRenderWindow behind (Rig/Mac/RenderWindow.swift, render copy only) makes every titled window the app
#     creates start at a window level BELOW the desktop picture (so no frame is ever drawn at the normal level), on every Space,
#     and switches the app to the accessory activation policy (no Dock icon, never frontmost). The window server still composites
#     the window (so glass, map tiles and annotations draw) but the wallpaper covers it: nothing appears on the desktop.
#  3. When the app says "content-ready" (Rig/Shared/LaunchTimer.swift) and the settle time has passed, this script runs
#     `screencapture -l <window id>`, which captures that one window only, from the window server, wherever it is.
#  4. It stops its own process (never anything else).
# `screencapture -l` needs Screen Recording permission for the process that runs it (Terminal, or the app hosting your shell).
# The script checks CGPreflightScreenCaptureAccess first (it does not prompt) and stops with a message if it is missing.
# Run one at a time: the log file and the process search are shared.
# EXIT STATUS: 0 only when the picture was actually taken from a window whose app said it was ready: 1 for a failed build, an app that
# did not start, quit early, never got the screen asked for (a content-ready line carrying "timeout=", or a "smoke: failed" line:
# the new shell prints content-ready after its own deadline too, but then also fails the smoke switch this script always passes) or
# a capture that is missing, empty or one flat colour (it cannot tell a wrong screen or a half-drawn window from a right one: look at
# the picture); 3 when Screen Recording is not allowed; 4 when the Mac's screen is locked (the window server draws nothing then).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. "$ROOT/scripts/rig-lines.sh"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
RENDER_ID="com.dwjames.iter.render"
APPEARANCE=light; SIZE=1280x820; SETTLE=4; RELEASE=0; BUILD=1; TIMEOUT=60; OUT=""; EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --light) APPEARANCE=light ;;
    --dark) APPEARANCE=dark ;;
    --size) SIZE="${2:?--size needs WxH}"; shift ;;
    --settle) SETTLE="${2:?--settle needs seconds}"; shift ;;
    --release) RELEASE=1 ;;
    --no-build) BUILD=0 ;;
    --timeout) TIMEOUT="${2:?--timeout needs seconds}"; shift ;;
    --) shift; EXTRA=("$@"); break ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) [ -z "$OUT" ] && OUT="$1" || { echo "one output path only (got '$OUT' and '$1')" >&2; exit 2; } ;;
  esac
  shift
done
[ -n "$OUT" ] || { echo "usage: scripts/shot-mac.sh [--light|--dark] [--size WxH] [--settle S] [--release] [--no-build] OUT.png [-- app switches]" >&2; exit 2; }
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
mkdir -p "$(dirname "$OUT")"
# A locked screen: the session's CGSSessionScreenIsLocked flag in the I/O Registry (absent when unlocked). Read only.
screen_locked() { [ "$(ioreg -n Root -d1 2>/dev/null | grep -c '"CGSSessionScreenIsLocked"=Yes')" -gt 0 ]; }   # grep -c, not -q: -q ends the pipe early and pipefail then reports ioreg's SIGPIPE
locked_stop() { echo "The Mac's screen is locked (CGSSessionScreenIsLocked), so screencapture -l cannot capture a window. Unlock it and run again." >&2; exit 4; }
screen_locked && locked_stop   # before the build: no point building for a shot that cannot be taken

if [ "$RELEASE" = 1 ]; then APP="$ROOT/build/render-release/Iter.app"; RENDER_ARGS=(--release); export ITER_DD="${ITER_DD:-build/DD-render-release}"; export ITER_OUT="$APP"
else APP="$ROOT/build/render/Iter.app"; RENDER_ARGS=(); export ITER_OUT="$APP"; fi
BIN="$APP/Contents/MacOS/Iter"
if [ "$BUILD" = 1 ]; then "$ROOT/scripts/render.sh" ${RENDER_ARGS[@]+"${RENDER_ARGS[@]}"} || exit 1; fi
[ -x "$BIN" ] || { echo "No render copy at $APP (run without --no-build)" >&2; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
[ "$ID" = "$RENDER_ID" ] || { echo "Refusing to launch: bundle id is '$ID', not $RENDER_ID" >&2; exit 1; }

# Screen Recording permission for the process that runs this script (checked, never requested: no dialog).
if ! /usr/bin/python3 -c '
import ctypes, sys
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
cg.CGPreflightScreenCaptureAccess.restype = ctypes.c_bool
sys.exit(0 if cg.CGPreflightScreenCaptureAccess() else 1)'; then
  echo "Screen Recording is not allowed for this shell's app, so screencapture -l would return a wrong image." >&2
  echo "Allow it in System Settings > Privacy & Security > Screen & System Audio Recording, then run again." >&2
  exit 3
fi

has() { case " ${EXTRA[*]-} " in *" $1 "*) return 0 ;; esac; return 1; }
ARGS=(-IterInMemoryStore YES)
has -IterSampleDataEnabled || ARGS+=(-IterSampleDataEnabled YES)
has -IterLocation || ARGS+=(-IterLocation 38.39,-109.87)
has -IterClock || ARGS+=(-IterClock 12)
SHOT_TZ="${ITER_SHOT_TZ:-America/Denver}"
# The quit-after switch is the app's own safety net: if this script dies, the app still goes away by itself.
has -IterSmokeQuitAfter || ARGS+=(-IterSmokeQuitAfter $((TIMEOUT + 60)))
ARGS+=(-IterRenderWindow behind -IterAppearance "$APPEARANCE" -IterWindowSize "$SIZE" ${EXTRA[@]+"${EXTRA[@]}"})

LOG="$ROOT/build/shot-mac.log"; mkdir -p "$ROOT/build"; : > "$LOG"
BEFORE="$(pgrep -f "$BIN" || true)"
PID=""
cleanup() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && { kill "$PID" 2>/dev/null; sleep 0.5; kill -0 "$PID" 2>/dev/null && kill -9 "$PID" 2>/dev/null; }; return 0; }
trap cleanup EXIT INT TERM
open -g -n --env "TZ=$SHOT_TZ" --stdout "$LOG" --stderr "$LOG" "$APP" --args "${ARGS[@]}"
for _ in $(seq 1 50); do
  for p in $(pgrep -f "$BIN" || true); do case " $BEFORE " in *" $p "*) ;; *) PID="$p" ;; esac; done
  [ -n "$PID" ] && break
  sleep 0.2
done
[ -n "$PID" ] || { echo "The render copy did not start" >&2; exit 1; }

WID=""
for _ in $(seq 1 $((TIMEOUT * 10))); do
  kill -0 "$PID" 2>/dev/null || { echo "The render copy exited before it was ready; log:" >&2; tail -5 "$LOG" >&2; exit 1; }
  WID="$(sed -n "s/^iter-rig: window id=\([0-9]*\) pid=$PID .*/\1/p" "$LOG" | head -1)"
  READY="$(grep -m1 "^iter-launch: content-ready" "$LOG" || true)"
  # The app prints content-ready after its own 25 s wait too, with "timeout=25s" in the detail (Rig/Mac/MacRig.swift): not a ready.
  # rig_ready_timed_out reads both forms: the old shells' " timeout=25s" and the new shell's " timeout=1" (Shell2ReadyLine.detail).
  if rig_ready_timed_out "$READY"; then echo "The app never reached the state asked for: its own wait timed out (it prints content-ready then too): $READY" >&2; exit 1; fi
  [ -n "$WID" ] && [ -n "$READY" ] && break
  WID=""
  sleep 0.1
done
[ -n "$WID" ] || { echo "No ready window after ${TIMEOUT}s; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
sleep "$SETTLE"
# The new shell (Shell2Ready.swift) prints content-ready after its deadline whether or not the screen is ready, then fails the smoke
# switch (always passed above) with "smoke: failed" and exits. So: no failure line, and the app still running, before the capture.
FAILLINE="$(grep -m1 '^smoke: failed' "$LOG" || true)"
[ -z "$FAILLINE" ] || { echo "The app said it never got the screen asked for ($FAILLINE); not capturing" >&2; exit 1; }
kill -0 "$PID" 2>/dev/null || { echo "The render copy quit before the capture (during the settle wait); log:" >&2; tail -5 "$LOG" >&2; exit 1; }
screen_locked && locked_stop
rm -f "$OUT"   # a failed capture must not leave an older picture that would pass the check below
if ! /usr/sbin/screencapture -x -o -l"$WID" "$OUT" 2>"$LOG.capture"; then cat "$LOG.capture" >&2; echo "screencapture failed for window $WID" >&2; exit 1; fi
# The picture must exist, hold pixels and not be one flat colour (the same check is in scripts/shot-ios.sh).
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
NOTE=""
# A new-shell build from before ` timeout=1` cannot say it timed out: the picture is taken, and the line says the ready was not verified.
if rig_new_shell "${ARGS[@]}" && ! rig_build_prints_exit_line "$APP"; then NOTE="; ready: not verified (no timeout marker in this build)"; fi
echo "wrote $OUT ($DIM px, $(wc -c < "$OUT" | tr -d ' ') bytes) window $WID of pid $PID, $APPEARANCE, $(grep -m1 '^iter-launch: content-ready' "$LOG" | sed 's/^iter-launch: //')$NOTE"
