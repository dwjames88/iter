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
#   --window-title TEXT   picture another window of the same app instead of the main one: the first window of the render copy whose title (as the window
#                         server names it) contains TEXT, any case, e.g. `--window-title Settings -- -IterShell new -IterPanel garage` for the Mac Settings
#                         window on its Garage tab (the shell asks for it at launch). Default unchanged: the main window. The window is waited for (up to
#                         --timeout), must be BELOW the desktop (the rig's rule for every titled window), and must not be key or the app frontmost: if it
#                         is on the desktop, or the app came to the front, nothing is captured and the script says so (exit 1). Never brought forward.
#   --probe               everything but the capture: launch, wait for the window (and, with --window-title, for that one), run the guards above, print the
#                         app's windows (layer, on-screen flag, bounds, title), stop the app. It is for finding out whether a window stays below the desktop and
#                         never key before a picture is asked for, so it runs ONLY while the screen is LOCKED (exit 4 otherwise).
#   --self-test           no app, no build, no capture: runs the retry and diagnostics code against a read-only list of another app's windows, with a
#                         capture that fails the first N times (N = 0, 2, 3), and prints PASS or FAIL.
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
# A capture that fails is tried again: two retries, 2 s apart (25 Dec: for about 15 minutes every shot with a sheet open failed with "could not create image from
# window <id>" while shots without a sheet worked, and the same build worked before and after; the cause is not known). When the last try fails the script prints
# what the window server says about the pid, as far as it can be read without touching anything: every window of the pid (id, layer, on-screen flag, alpha,
# bounds, title), whether the target is among them, whether some app's layer-0 window covers the whole main display (a full-screen Space: the render copy's windows
# are not shown there and screencapture -l fails), the lock, the frontmost app. Exit status still 1.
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
APPEARANCE=light; SIZE=1280x820; SETTLE=4; RELEASE=0; BUILD=1; TIMEOUT=60; OUT=""; EXTRA=(); WINDOW_TITLE=""; SELFTEST=0; PROBE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --light) APPEARANCE=light ;;
    --dark) APPEARANCE=dark ;;
    --size) SIZE="${2:?--size needs WxH}"; shift ;;
    --settle) SETTLE="${2:?--settle needs seconds}"; shift ;;
    --release) RELEASE=1 ;;
    --no-build) BUILD=0 ;;
    --timeout) TIMEOUT="${2:?--timeout needs seconds}"; shift ;;
    --window-title) WINDOW_TITLE="${2:?--window-title needs text}"; shift ;;
    --self-test) SELFTEST=1 ;;
    --probe) PROBE=1 ;;
    --) shift; EXTRA=("$@"); break ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) [ -z "$OUT" ] && OUT="$1" || { echo "one output path only (got '$OUT' and '$1')" >&2; exit 2; } ;;
  esac
  shift
done
[ "$SELFTEST" = 1 ] || [ "$PROBE" = 1 ] || [ -n "$OUT" ] || { echo "usage: scripts/shot-mac.sh [--light|--dark] [--size WxH] [--settle S] [--release] [--no-build] [--window-title TEXT] OUT.png [-- app switches]" >&2; exit 2; }
if [ "$SELFTEST" = 0 ] && [ -n "$OUT" ]; then case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac; mkdir -p "$(dirname "$OUT")"; fi
# ---- the window server's view (read only; needs the Screen Recording permission checked below for window titles) ----
WINFO_PY='
import ctypes, sys
cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
cf = ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
P = ctypes.c_void_p
cf.CFArrayGetCount.restype = ctypes.c_long; cf.CFArrayGetCount.argtypes = [P]
cf.CFArrayGetValueAtIndex.restype = P; cf.CFArrayGetValueAtIndex.argtypes = [P, ctypes.c_long]
cf.CFDictionaryGetValue.restype = P; cf.CFDictionaryGetValue.argtypes = [P, P]
cf.CFStringCreateWithCString.restype = P; cf.CFStringCreateWithCString.argtypes = [P, ctypes.c_char_p, ctypes.c_uint32]
cf.CFStringGetCString.restype = ctypes.c_bool; cf.CFStringGetCString.argtypes = [P, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
cf.CFNumberGetValue.restype = ctypes.c_bool; cf.CFNumberGetValue.argtypes = [P, ctypes.c_int, P]
cf.CFBooleanGetValue.restype = ctypes.c_bool; cf.CFBooleanGetValue.argtypes = [P]
cg.CGWindowListCopyWindowInfo.restype = P; cg.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
cg.CGWindowLevelForKey.restype = ctypes.c_int32; cg.CGWindowLevelForKey.argtypes = [ctypes.c_int32]
cg.CGMainDisplayID.restype = ctypes.c_uint32
class Rect(ctypes.Structure): _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double), ("w", ctypes.c_double), ("h", ctypes.c_double)]
cg.CGDisplayBounds.argtypes = [ctypes.c_uint32]; cg.CGDisplayBounds.restype = Rect
K = lambda k: cf.CFStringCreateWithCString(None, k.encode(), 0x08000100)
def num(d, k):
    v = cf.CFDictionaryGetValue(d, K(k)); x = ctypes.c_double(0)
    return x.value if v and cf.CFNumberGetValue(v, 6, ctypes.byref(x)) else None
def text(d, k):
    v = cf.CFDictionaryGetValue(d, K(k))
    if not v: return ""
    b = ctypes.create_string_buffer(512); cf.CFStringGetCString(v, b, 512, 0x08000100); return b.value.decode("utf-8", "replace")
def windows():
    arr, rows = cg.CGWindowListCopyWindowInfo(0, 0), []   # every window, on screen or not
    for i in range(cf.CFArrayGetCount(arr)):
        d = cf.CFArrayGetValueAtIndex(arr, i)
        b = cf.CFDictionaryGetValue(d, K("kCGWindowBounds")); on = cf.CFDictionaryGetValue(d, K("kCGWindowIsOnscreen"))
        rows.append(dict(id=int(num(d, "kCGWindowNumber") or 0), pid=int(num(d, "kCGWindowOwnerPID") or 0), owner=text(d, "kCGWindowOwnerName"), name=text(d, "kCGWindowName"),
                         layer=int(num(d, "kCGWindowLayer") or 0), onscreen=bool(on and cf.CFBooleanGetValue(on)), alpha=num(d, "kCGWindowAlpha") or 0.0,
                         b=[int(num(b, m) or 0) for m in ("X", "Y", "Width", "Height")] if b else [0, 0, 0, 0]))
    return rows
def line(w): return "id=%d layer=%d onscreen=%s alpha=%.2f bounds=%d,%d,%dx%d title=\"%s\"" % (w["id"], w["layer"], "yes" if w["onscreen"] else "no", w["alpha"], *w["b"], w["name"])
mode = sys.argv[1]
if mode == "desktoplevel": print(cg.CGWindowLevelForKey(2))
elif mode == "list":
    rows = sorted((w for w in windows() if w["pid"] == int(sys.argv[2])), key=lambda w: w["id"])
    mark = int(sys.argv[3]) if len(sys.argv) > 3 else -1
    for w in rows: print(("  * " if w["id"] == mark else "    ") + line(w))
    if not rows: print("    the window server lists NO window of pid %s" % sys.argv[2])
elif mode == "has":   # PID WID: 0 when that window is among the pid'"'"'s
    sys.exit(0 if any(w["pid"] == int(sys.argv[2]) and w["id"] == int(sys.argv[3]) for w in windows()) else 1)
elif mode == "find":   # PID TEXT: "ID LAYER" of the first window of the pid whose title contains TEXT
    for w in sorted((w for w in windows() if w["pid"] == int(sys.argv[2])), key=lambda w: w["id"]):
        if sys.argv[3].lower() in w["name"].lower(): print(w["id"], w["layer"]); break
    else: sys.exit(1)
elif mode == "space":   # "no", or "yes: OWNER WxH" for a layer-0 window that covers the whole main display
    r = cg.CGDisplayBounds(cg.CGMainDisplayID())
    for w in windows():
        if w["layer"] == 0 and w["onscreen"] and w["b"][2] >= r.w * 0.98 and w["b"][3] >= r.h * 0.98: print("yes: %s %dx%d" % (w["owner"], w["b"][2], w["b"][3])); break
    else: print("no")
elif mode == "other":   # a window of some other app, for the self-test: "PID WID OWNER"
    for w in windows():
        if w["owner"] in ("Finder", "Dock", "SystemUIServer") and w["pid"] > 1: print(w["pid"], w["id"], w["owner"]); break
    else: sys.exit(1)
'
winfo() { /usr/bin/python3 -I -c "$WINFO_PY" "$@"; }
# The frontmost app's pid (lsappinfo, read only); empty when it cannot be read.
front_pid() { local a; a="$(lsappinfo front 2>/dev/null)"; [ -n "$a" ] && lsappinfo info -only pid "$a" 2>/dev/null | sed -n 's/.*"pid"=\([0-9]*\).*/\1/p'; }
front_name() { local a; a="$(lsappinfo front 2>/dev/null)"; [ -n "$a" ] && lsappinfo info -only name "$a" 2>/dev/null | sed -n 's/^"\(.*\)" ASN.*/\1/p'; }

# do_capture WID OUT: the one real capture. (The self-test replaces it.)
do_capture() { /usr/sbin/screencapture -x -o -l"$1" "$2" 2>"$LOG.capture"; }
# capture_window WID OUT: up to three tries, 2 s apart. Sets ATTEMPTS. Returns 0 with a picture written, 1 after the third failure.
capture_window() {
  local wid="$1" out="$2" try=1
  while :; do
    ATTEMPTS=$try
    rm -f "$out"
    if do_capture "$wid" "$out"; then return 0; fi
    echo "screencapture failed for window $wid (try $try of 3): $(tr '\n' ' ' < "$LOG.capture" | cut -c1-200)" >&2
    [ "$try" -ge 3 ] && return 1
    echo "  trying again in 2 s" >&2
    sleep 2; try=$((try + 1))
  done
}
# capture_diagnostics PID WID: what the window server says, printed after the last failure.
capture_diagnostics() {
  local pid="$1" wid="$2" fp; fp="$(front_pid)"
  echo "shot-mac: the capture failed 3 times for window $wid. What the window server says (read only; * marks the target):" >&2
  echo "  windows of pid $pid (every window, on screen or not; layer, on-screen flag, bounds):" >&2
  winfo list "$pid" "$wid" >&2
  if winfo has "$pid" "$wid"; then echo "  the target window $wid is in that list" >&2; else echo "  the target window $wid is NOT in that list: the window is gone, or was never this app's" >&2; fi
  echo "  full-screen Space: $(winfo space) (yes = some app's layer-0 window covers the main display: a full-screen Space, where the render copy's windows are not on screen and screencapture -l fails)" >&2
  if screen_locked; then echo "  screen locked: yes" >&2; else echo "  screen locked: no" >&2; fi
  echo "  frontmost app: $(front_name) (pid ${fp:-unknown}); the render copy is pid $pid" >&2
  if /usr/bin/python3 -I -c 'import ctypes,sys; cg=ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"); cg.CGPreflightScreenCaptureAccess.restype=ctypes.c_bool; sys.exit(0 if cg.CGPreflightScreenCaptureAccess() else 1)'; then echo "  Screen Recording: allowed" >&2; else echo "  Screen Recording: NOT allowed" >&2; fi
}

# A locked screen: the session's CGSSessionScreenIsLocked flag in the I/O Registry (absent when unlocked). Read only.
screen_locked() { [ "$(ioreg -n Root -d1 2>/dev/null | grep -c '"CGSSessionScreenIsLocked"=Yes')" -gt 0 ]; }   # grep -c, not -q: -q ends the pipe early and pipefail then reports ioreg's SIGPIPE
locked_stop() { echo "The Mac's screen is locked (CGSSessionScreenIsLocked), so screencapture -l cannot capture a window. Unlock it and run again." >&2; exit 4; }
if [ "$SELFTEST" = 1 ]; then
  # No app, no build, no capture: the retry and diagnostics code against ANOTHER app's windows (read only), with a capture that fails the first N times.
  LOG="$ROOT/build/shot-mac-selftest.log"; mkdir -p "$ROOT/build"; : > "$LOG"
  TARGET="$(winfo other)" || { echo "shot-mac: SELF-TEST FAIL, no Finder, Dock or SystemUIServer window to read (Screen Recording allowed?)"; exit 1; }
  set -- $TARGET; SPID="$1"; SWID="$2"; SOWNER="$3"
  FAILS=0
  do_capture() { local n; n=$(cat "$LOG.count" 2>/dev/null || echo 0); n=$((n + 1)); echo $n > "$LOG.count"; if [ "$n" -le "$FAILS" ]; then echo "screencapture: could not create image from window $1 (self-test, try $n)" > "$LOG.capture"; return 1; fi; : > "$2"; return 0; }
  RESULT=""; FAILED=0
  for FAILS in 0 2 3; do
    rm -f "$LOG.count"; T0=$SECONDS; ATTEMPTS=0
    capture_window "$SWID" "$ROOT/build/shot-mac-selftest.png" 2>"$LOG.err"; RC=$?; TOOK=$((SECONDS - T0))
    if [ "$FAILS" -ge 3 ]; then capture_diagnostics "$SPID" "$SWID" 2>>"$LOG.err"; fi
    want_rc=0; [ "$FAILS" -ge 3 ] && want_rc=1
    want_att=$((FAILS + 1)); [ "$FAILS" -ge 3 ] && want_att=3
    want_min=$(( (want_att - 1) * 2 ))
    ok=yes; [ "$RC" -eq "$want_rc" ] && [ "$ATTEMPTS" -eq "$want_att" ] && [ "$TOOK" -ge "$want_min" ] && [ "$TOOK" -le $((want_min + 3)) ] || ok=NO
    echo "self-test: the first $FAILS capture(s) fail -> status $RC after $ATTEMPTS attempt(s), ${TOOK} s (expected status $want_rc, $want_att attempts, at least $want_min s): $ok"
    [ "$ok" = yes ] || FAILED=1
  done
  echo "--- what the last (failing) run printed:"; sed 's/^/    /' "$LOG.err"
  for want in "windows of pid $SPID" "layer=" "onscreen=" "bounds=" "full-screen Space: " "frontmost app: " "the target window $SWID is in that list" "trying again in 2 s"; do
    grep -qF -- "$want" "$LOG.err" || { echo "self-test: the diagnostics lack: $want"; FAILED=1; }
  done
  rm -f "$ROOT/build/shot-mac-selftest.png" "$LOG.count"
  if [ "$FAILED" -eq 0 ]; then echo "shot-mac: SELF-TEST PASS, a capture that fails is tried 3 times 2 s apart and succeeds on the third; a capture that never works exits 1 after printing the windows of pid $SPID ($SOWNER), their layers, on-screen flags and bounds, and the full-screen Space and lock state"; exit 0; fi
  echo "shot-mac: SELF-TEST FAIL, see above"; exit 1
fi

if [ "$PROBE" = 1 ]; then screen_locked || { echo "--probe launches the render copy and may bring a window forward; it runs only while the Mac's screen is locked (it is not)." >&2; exit 4; }
else screen_locked && locked_stop; fi   # before the build: no point building for a shot that cannot be taken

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
if [ -n "$WINDOW_TITLE" ]; then
  # Another window of the same app (the Settings window the shell opens at launch): wait for the window server to list one whose title has the text, then refuse
  # it unless it is below the desktop and the app is neither frontmost nor holding a key window. The rig puts every titled window it sees below the desktop; this
  # only checks that it did. Nothing here activates, raises or clicks anything.
  TWID=""; TLAYER=""
  for _ in $(seq 1 $((TIMEOUT * 4))); do
    kill -0 "$PID" 2>/dev/null || { echo "The render copy exited while waiting for a window titled '$WINDOW_TITLE'; log:" >&2; tail -5 "$LOG" >&2; exit 1; }
    FOUND="$(winfo find "$PID" "$WINDOW_TITLE" 2>/dev/null || true)"
    if [ -n "$FOUND" ]; then TWID="${FOUND%% *}"; TLAYER="${FOUND##* }"; break; fi
    sleep 0.25
  done
  if [ -z "$TWID" ]; then
    echo "No window of pid $PID has a title containing '$WINDOW_TITLE' after ${TIMEOUT}s. Its windows:" >&2; winfo list "$PID" >&2
    echo "(did the launch switches ask for it? Settings opens with: -- -IterShell new -IterPanel garage)" >&2; exit 1
  fi
  DESKTOP_LEVEL="$(winfo desktoplevel)"
  if [ "$TLAYER" -ge "$DESKTOP_LEVEL" ]; then
    echo "The window titled '$WINDOW_TITLE' (id $TWID) is at layer $TLAYER, not below the desktop (the desktop picture is at $DESKTOP_LEVEL): the owner could see it. Not capturing; stopping the render copy. Its windows:" >&2; winfo list "$PID" "$TWID" >&2; exit 1
  fi
  RIGLINE="$(grep -m1 "^iter-rig: window id=$TWID pid=$PID " "$LOG" || true)"
  case "$RIGLINE" in *" key=true"*|*" active=true"*) echo "The window titled '$WINDOW_TITLE' (id $TWID) was key or the app active when the rig placed it: $RIGLINE. Not capturing; stopping the render copy." >&2; exit 1 ;; esac
  [ "$(front_pid)" != "$PID" ] || { echo "The render copy is the frontmost app (pid $PID): something brought it forward. Not capturing; stopping the render copy." >&2; exit 1; }
  echo "shot-mac: window '$WINDOW_TITLE': id $TWID at layer $TLAYER (below the desktop at $DESKTOP_LEVEL), not key, app not frontmost${RIGLINE:+; rig: ${RIGLINE#iter-rig: }}" >&2
  WID="$TWID"
fi
sleep "$SETTLE"
# The new shell (Shell2Ready.swift) prints content-ready after its deadline whether or not the screen is ready, then fails the smoke
# switch (always passed above) with "smoke: failed" and exits. So: no failure line, and the app still running, before the capture.
FAILLINE="$(grep -m1 '^smoke: failed' "$LOG" || true)"
[ -z "$FAILLINE" ] || { echo "The app said it never got the screen asked for ($FAILLINE); not capturing" >&2; exit 1; }
kill -0 "$PID" 2>/dev/null || { echo "The render copy quit before the capture (during the settle wait); log:" >&2; tail -5 "$LOG" >&2; exit 1; }
if [ "$PROBE" = 1 ]; then
  echo "shot-mac: probe, the windows of pid $PID after the settle wait (nothing captured):" >&2; winfo list "$PID" "$WID" >&2
  echo "  full-screen Space: $(winfo space); frontmost app: $(front_name) (pid $(front_pid)); the rig's own lines:" >&2; grep "^iter-rig:" "$LOG" | sed 's/^/    /' >&2
  echo "shot-mac: PROBE OK, window $WID${WINDOW_TITLE:+ ('$WINDOW_TITLE')} of pid $PID passed the guards; no picture was taken"; exit 0
fi
screen_locked && locked_stop
rm -f "$OUT"   # a failed capture must not leave an older picture that would pass the check below
if [ -n "$WINDOW_TITLE" ] && [ "$(front_pid)" = "$PID" ]; then echo "The render copy became the frontmost app during the settle wait. Not capturing; stopping the render copy." >&2; exit 1; fi
ATTEMPTS=0
if ! capture_window "$WID" "$OUT"; then capture_diagnostics "$PID" "$WID"; echo "screencapture failed for window $WID" >&2; exit 1; fi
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
[ "$ATTEMPTS" -le 1 ] || NOTE="$NOTE; capture took $ATTEMPTS tries"
echo "wrote $OUT ($DIM px, $(wc -c < "$OUT" | tr -d ' ') bytes) window $WID of pid $PID${WINDOW_TITLE:+ ('$WINDOW_TITLE')}, $APPEARANCE, $(grep -m1 '^iter-launch: content-ready' "$LOG" | sed 's/^iter-launch: //')$NOTE"
