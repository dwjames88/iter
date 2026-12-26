#!/bin/bash
# Hidden smoke launch of the Mac render copy (com.dwjames.iter.render): builds it (scripts/render.sh), launches it with
# `open -g -j -n` (background, hidden, new instance: it is never activated or fronted), waits for it to quit by itself or
# stops its own PID after a timeout, and reports what happened.
#   scripts/smoke-mac.sh [--no-build] [--timeout SECONDS] [-- <extra app args>]
#   scripts/smoke-mac.sh -- -IterShell old -IterSeedTrip YES -IterSection trip -IterSmokeQuitAfter 8   (the new interface is the app's default: name `-IterShell old` for an old-shell run)
# Always passes: -IterInMemoryStore YES -IterLocation 38.39,-109.87 -IterSampleDataEnabled YES -IterSmokeQuitAfter 8
# (each unless the caller passes its own). The app's stdout and stderr go to build/smoke-mac.log.
#
# Switches the Mac shell implements (Mac/Sources/App/SmokeSwitches.swift):
#   -IterSmokeQuitAfter N   once the first window's content has loaded, log one line to stdout starting with "smoke: ready"
#                           (what it loaded: section, counts, store kind), then quit itself with exit 0 after N seconds. On a
#                           failure to load, log "smoke: failed <reason>" and exit non-zero straight away.
#   plus the contract in LaunchOptions: -IterInMemoryStore, -IterLocation, -IterSampleDataEnabled, -IterSection, -IterSeedTrip.
# Result: exit 0 = quit by itself and "smoke: ready" was logged; 1 = anything else (timeout, no ready line, a new crash
# report, "smoke: failed"); 3 = nothing failed but the new shell's clean exit could not be verified (below).
# EXIT STATUS: the app is started with `open`, so it is not this script's child and its own exit status cannot be read. What the script
# does check: the ready line, no failure line, no new crash report, no timeout kill, no `content-ready` line that says its own wait
# timed out (" timeout=", the old shells' " timeout=25s" and the new shell's " timeout=1"), and that the app stayed up for (about) the
# -IterSmokeQuitAfter seconds it was told to: a process that is gone sooner than that after its ready line crashed or exited early, and
# fails the run even with no crash report yet. After the app is gone the script waits ITER_SMOKE_CRASH_WAIT seconds (default 3) for a
# late crash report before it passes.
# THE QUIT (new shell, the app's default since 26 Dec; every run but one with `-IterShell old`): a run also needs the line `smoke: exit clean`, which the new shell prints just before it
# terminates itself (Shell2ReadyLine.cleanExit), AFTER the ready line. Present: "Clean exit: verified", SMOKE PASS, exit 0. Absent from a
# build that prints it: the app never reached its quit (a crash or a kill): SMOKE FAIL, exit 1. Absent because the build predates the line
# (its binary has no such text): "Clean exit: not verified" and "SMOKE NOT VERIFIED", exit 3, never a full pass. The OLD shell prints no
# such line, so an old-shell run keeps its verdict (SMOKE PASS, exit 0) and says "Clean exit: not verified" beside it: its quit is only
# checked by the early-exit test above.
# Environment: ITER_DD (derived data, used by render.sh), ITER_OUT (the render copy to launch, default build/render/Iter.app), ITER_SMOKE_CRASH_WAIT, ITER_SMOKE_REPORTS_DIR (where crash reports are looked for; default ~/Library/Logs/DiagnosticReports: for the stub probe only).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
. "$ROOT/scripts/rig-lines.sh"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"   # Xcode 27.2, not the beta xcode-select points at; override from the environment
RENDER_ID="com.dwjames.iter.render"
APP="${ITER_OUT:-$ROOT/build/render/Iter.app}"   # ITER_OUT: another render copy (scripts/probes use a stub app); its bundle id must still be the render id
BIN="$APP/Contents/MacOS/Iter"
BUILD=1; TIMEOUT=30; EXTRA=()
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) BUILD=0 ;;
    --timeout) TIMEOUT="${2:?--timeout needs seconds}"; shift ;;
    --) shift; EXTRA=("$@"); break ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
if [ "$BUILD" = 1 ]; then "$ROOT/scripts/render.sh" || exit 1; fi
[ -x "$BIN" ] || { echo "No render copy at $APP (run without --no-build)" >&2; exit 1; }
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
if [ "$ID" != "$RENDER_ID" ]; then echo "Refusing to launch: bundle id is '$ID', not $RENDER_ID" >&2; exit 1; fi

has() { case " ${EXTRA[*]-} " in *" $1 "*) return 0 ;; esac; return 1; }
ARGS=(-IterInMemoryStore YES)
has -IterLocation || ARGS+=(-IterLocation 38.39,-109.87)
has -IterSampleDataEnabled || ARGS+=(-IterSampleDataEnabled YES)
has -IterSmokeQuitAfter || ARGS+=(-IterSmokeQuitAfter 8)
ARGS+=(${EXTRA[@]+"${EXTRA[@]}"})

LOG="$ROOT/build/smoke-mac.log"; mkdir -p "$ROOT/build"; : > "$LOG"
MARK="$(mktemp "${TMPDIR:-/tmp}/iter-smoke.XXXXXX")"
BEFORE="$(pgrep -f "$BIN" || true)"
START=$(date +%s)
open -g -j -n --stdout "$LOG" --stderr "$LOG" "$APP" --args "${ARGS[@]}"
PID=""
for _ in $(seq 1 50); do
  for p in $(pgrep -f "$BIN" || true); do case " $BEFORE " in *" $p "*) ;; *) PID="$p" ;; esac; done
  [ -n "$PID" ] && break
  sleep 0.2
done
[ -n "$PID" ] || { echo "The render copy did not start" >&2; rm -f "$MARK"; exit 1; }
echo "Launched render copy (hidden), pid $PID, args: ${ARGS[*]}"
# How long the app was told to stay up after its ready line (a whole number of seconds; the app reads the first -IterSmokeQuitAfter).
QUIT_AFTER=""; prev=""
for a in "${ARGS[@]}"; do [ "$prev" = -IterSmokeQuitAfter ] && [ -z "$QUIT_AFTER" ] && QUIT_AFTER="$a"; prev="$a"; done
KILLED=0; T_READY=""; T_GONE=""
for _ in $(seq 1 $((TIMEOUT * 5))); do
  [ -z "$T_READY" ] && grep -q "smoke: ready" "$LOG" && T_READY=$(date +%s)
  kill -0 "$PID" 2>/dev/null || { T_GONE=$(date +%s); break; }
  sleep 0.2
done
if kill -0 "$PID" 2>/dev/null; then
  kill "$PID" 2>/dev/null; sleep 1; kill -0 "$PID" 2>/dev/null && kill -9 "$PID" 2>/dev/null
  KILLED=1
fi
ELAPSED=$(( $(date +%s) - START ))
READY="$(grep -m1 "smoke: ready" "$LOG" || true)"
FAILED="$(grep -m1 "smoke: failed" "$LOG" || true)"
# A crash report is written a moment after the crash: when the app is gone by itself, give a late one a few seconds to appear.
CRASH_WAIT="${ITER_SMOKE_CRASH_WAIT:-3}"; case "$CRASH_WAIT" in ''|*[!0-9]*) CRASH_WAIT=3 ;; esac
CRASH=""
for ((w = 0; ; w++)); do
  CRASH="$(find "${ITER_SMOKE_REPORTS_DIR:-$HOME/Library/Logs/DiagnosticReports}" -name 'Iter-*.ips' -newer "$MARK" 2>/dev/null | head -1)"
  [ -n "$CRASH" ] || [ "$KILLED" = 1 ] || [ "$w" -ge "$CRASH_WAIT" ] && break
  sleep 1
done
rm -f "$MARK"
# The ready line the rig's timer printed (not the smoke one): a timed-out wait carries " timeout=" (the screen asked for never came).
CONTENT_READY="$(grep -m1 '^iter-launch: content-ready' "$LOG" || true)"
TIMEDOUT=""; [ -n "$CONTENT_READY" ] && rig_ready_timed_out "$CONTENT_READY" && TIMEDOUT="$CONTENT_READY"
# The new shell's quit: `smoke: exit clean` after the ready line.
LN_READY="$(grep -n -m1 "smoke: ready" "$LOG" | cut -d: -f1)"; LN_EXIT="$(grep -n -m1 -x -F "$RIG_CLEAN_EXIT_LINE" "$LOG" | cut -d: -f1)"
EXIT_SEEN=0; [ -n "$LN_READY" ] && [ -n "$LN_EXIT" ] && [ "$LN_EXIT" -gt "$LN_READY" ] && EXIT_SEEN=1
NEW_SHELL=0; rig_new_shell "${ARGS[@]}" && NEW_SHELL=1
BUILD_PRINTS=0; rig_build_prints_exit_line "$APP" && BUILD_PRINTS=1
[ -n "$READY" ] && [ -z "$T_READY" ] && T_READY="$T_GONE"   # ready and gone between two looks: zero seconds after ready
EARLY=""
if [ "$KILLED" = 0 ] && [ -n "$T_READY" ] && [ -n "$T_GONE" ]; then
  case "$QUIT_AFTER" in ''|*[!0-9]*) ;; *) [ $((T_GONE - T_READY)) -lt $((QUIT_AFTER - 2)) ] && EARLY="gone $((T_GONE - T_READY)) s after its ready line, before the $QUIT_AFTER s it was told to stay up (-IterSmokeQuitAfter): a crash or an early exit" ;; esac
fi
[ "$KILLED" = 1 ] && echo "Status: still running after ${TIMEOUT}s; stopped pid $PID (not a clean quit)" || echo "Status: quit by itself after ${ELAPSED}s"
[ -n "$READY" ] && echo "Ready line: $READY" || echo "Ready line: none (no 'smoke: ready' in $LOG)"
[ -n "$FAILED" ] && echo "Failure line: $FAILED"
[ -n "$TIMEDOUT" ] && echo "Screen never ready: the app's own wait timed out: $TIMEDOUT"
[ -n "$CRASH" ] && echo "Crash report: $CRASH"
[ -n "$EARLY" ] && echo "Early exit: $EARLY"
echo "Log: $LOG ($(wc -l < "$LOG" | tr -d ' ') lines)"
VERDICT="$(rig_exit_verdict "$NEW_SHELL" "$BUILD_PRINTS" "$EXIT_SEEN")"
case "$VERDICT" in
  verified) echo "Clean exit: verified (\"$RIG_CLEAN_EXIT_LINE\" after the ready line)" ;;
  missing) echo "Clean exit: MISSING (this build prints \"$RIG_CLEAN_EXIT_LINE\" just before it quits, and it is not in the log after the ready line: the app never reached its quit)" ;;
  unverified) echo "Clean exit: not verified (this build prints no \"$RIG_CLEAN_EXIT_LINE\" line; the build predates it)"
              echo "Ready: not verified (no timeout marker in this build)" ;;
  old-shell) echo "Clean exit: not verified (the old shell prints no \"$RIG_CLEAN_EXIT_LINE\" line)" ;;
esac
if [ "$KILLED" = 0 ] && [ -n "$READY" ] && [ -z "$FAILED" ] && [ -z "$CRASH" ] && [ -z "$EARLY" ] && [ -z "$TIMEDOUT" ]; then
  case "$VERDICT" in
    verified|old-shell) echo "SMOKE PASS"; exit 0 ;;
    unverified) echo "SMOKE NOT VERIFIED"; exit 3 ;;
  esac
fi
echo "SMOKE FAIL"; exit 1
