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
# Always passes -IterInMemoryStore YES -IterSampleDataEnabled YES and -IterLocation 38.39,-109.87 (each unless you pass your own).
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
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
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
# The quit-after switch is the app's own safety net: if this script dies, the app still goes away by itself.
has -IterSmokeQuitAfter || ARGS+=(-IterSmokeQuitAfter $((TIMEOUT + 60)))
ARGS+=(-IterRenderWindow behind -IterAppearance "$APPEARANCE" -IterWindowSize "$SIZE" ${EXTRA[@]+"${EXTRA[@]}"})

LOG="$ROOT/build/shot-mac.log"; mkdir -p "$ROOT/build"; : > "$LOG"
BEFORE="$(pgrep -f "$BIN" || true)"
PID=""
cleanup() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && { kill "$PID" 2>/dev/null; sleep 0.5; kill -0 "$PID" 2>/dev/null && kill -9 "$PID" 2>/dev/null; }; return 0; }
trap cleanup EXIT INT TERM
open -g -n --stdout "$LOG" --stderr "$LOG" "$APP" --args "${ARGS[@]}"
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
  [ -n "$WID" ] && grep -q "^iter-launch: content-ready" "$LOG" && break
  WID=""
  sleep 0.1
done
[ -n "$WID" ] || { echo "No ready window after ${TIMEOUT}s; log:" >&2; tail -8 "$LOG" >&2; exit 1; }
sleep "$SETTLE"
if ! /usr/sbin/screencapture -x -o -l"$WID" "$OUT" 2>"$LOG.capture"; then cat "$LOG.capture" >&2; echo "screencapture failed for window $WID" >&2; exit 1; fi
[ -s "$OUT" ] || { echo "screencapture wrote nothing for window $WID" >&2; exit 1; }
DIM="$(sips -g pixelWidth -g pixelHeight "$OUT" | awk '/pixel/{printf "%s ", $2}')"
echo "wrote $OUT ($DIM px, $(wc -c < "$OUT" | tr -d ' ') bytes) window $WID of pid $PID, $APPEARANCE, $(grep -m1 '^iter-launch: content-ready' "$LOG" | sed 's/^iter-launch: //')"
