#!/bin/bash
# Runs every function of scripts/rig-lines.sh on the lines the apps really print, and the verdict table of scripts/smoke-mac.sh.
# It starts no app and no simulator and builds nothing. Ends with "rig-lines-selftest: PASS, N checks" or "FAIL, k of N checks"; exit 0 only on PASS.
#   scripts/probes/rig-lines-selftest.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/rig-lines.sh"
N=0; BAD=0
check() { # description, expected status (0 or 1), command...
  local what="$1" want="$2"; shift 2; N=$((N + 1))
  "$@" >/dev/null 2>&1; local got=$?
  if [ "$got" -ne "$want" ]; then BAD=$((BAD + 1)); echo "FAIL: $what (status $got, wanted $want)"; fi
}
same() { # description, expected text, actual text
  N=$((N + 1)); if [ "$2" != "$3" ]; then BAD=$((BAD + 1)); echo "FAIL: $1 (got \"$3\", wanted \"$2\")"; fi
}

# The ready lines. The first three are Shell2ReadyLine.detail's own output (IterShellTests/Shell2ReadyLineTests.swift pins them); the
# fourth is what the old shells print (Rig/Mac/MacRig.swift, Rig/iOS/IOSRig.swift) when their own 25 s wait ran out.
check "the new shell's timed-out line is refused" 0 rig_ready_timed_out "iter-launch: content-ready ms=25412 t=1812807030.512 panel=place trips=0 results=0 timeout=1"
check "the new shell's ready line is not refused" 1 rig_ready_timed_out "iter-launch: content-ready ms=1388 t=1812807001.488 panel=trip trips=1 results=0"
check "the new shell's home line is not refused" 1 rig_ready_timed_out "iter-launch: content-ready ms=902 t=1812807000.992 panel=home trips=3 results=0"
check "the old shells' timed-out line is refused" 0 rig_ready_timed_out "iter-launch: content-ready ms=25301 t=1812807030.401 timeout=25s"
check "an old shell's ready line is not refused" 1 rig_ready_timed_out "iter-launch: content-ready ms=1310 t=1812807001.410 route=trip trips=1"
check "an empty line is not a timeout" 1 rig_ready_timed_out ""

# The words themselves are the app's: the probe fails if Shell2ReadyLine.swift stops printing them (a script reading a word nobody prints).
SRC="$ROOT/Packages/Iter/Sources/IterShell/Shell2ReadyLine.swift"
check "Shell2ReadyLine prints the clean-exit line this file reads" 0 grep -qF "static let cleanExit = \"$RIG_CLEAN_EXIT_LINE\"" "$SRC"
check "Shell2ReadyLine's timed-out detail is the word the scripts refuse" 0 grep -qF '" timeout=1"' "$SRC"

# The switches.
check "-IterShell new" 0 rig_new_shell -IterInMemoryStore YES -IterShell new -IterPanel trip
check "-IterShell NEW (any case)" 0 rig_new_shell -IterShell NEW
check "-IterShell old" 1 rig_new_shell -IterShell old
check "-IterShell OLD (any case)" 1 rig_new_shell -IterShell OLD
check "no -IterShell: the new interface is the default" 0 rig_new_shell -IterInMemoryStore YES -IterPanel trip
check "-IterShell as the last word: no value, the default" 0 rig_new_shell -IterPanel trip -IterShell
check "-IterShell with a value this build does not know: the default" 0 rig_new_shell -IterShell both
check "a value named old that is not -IterShell's" 0 rig_new_shell -IterPanel old
check "the first -IterShell wins, as LaunchOptions reads it" 1 rig_new_shell -IterShell old -IterShell new

# The quit: what a smoke run that otherwise passed may say (new-shell, build prints the line, line seen).
same "old shell: nothing to require" old-shell "$(rig_exit_verdict 0 0 0)"
same "old shell with a build that prints the line, none seen" old-shell "$(rig_exit_verdict 0 1 0)"
same "new shell, line seen" verified "$(rig_exit_verdict 1 1 1)"
same "new shell, line seen from a build whose strings were not read" verified "$(rig_exit_verdict 1 0 1)"
same "new shell, build prints the line, none seen: the app never reached its quit" missing "$(rig_exit_verdict 1 1 0)"
same "new shell, build predates the line: never a full pass" unverified "$(rig_exit_verdict 1 0 0)"

# A build's binary: the text is found in a file that holds it and not in one that does not (a scratch bundle, nothing launched).
D="$(mktemp -d "${TMPDIR:-/tmp}/rig-lines.XXXXXX")" || exit 1
trap 'rm -rf "$D"' EXIT
mkdir -p "$D/with.app/Contents/MacOS" "$D/without.app/Contents/MacOS" "$D/dylib.app/Contents/MacOS"
printf 'xx\0%s\0yy\0' "$RIG_CLEAN_EXIT_LINE" > "$D/with.app/Contents/MacOS/Iter"
printf 'xx\0smoke: ready\0yy\0' > "$D/without.app/Contents/MacOS/Iter"
printf 'xx\0yy\0' > "$D/dylib.app/Contents/MacOS/Iter"; printf 'ab\0%s\0cd\0' "$RIG_CLEAN_EXIT_LINE" > "$D/dylib.app/Contents/MacOS/Iter.debug.dylib"
check "a binary with the exit line" 0 rig_build_prints_exit_line "$D/with.app"
check "a binary without it" 1 rig_build_prints_exit_line "$D/without.app"
check "a Debug build keeps it in the dylib" 0 rig_build_prints_exit_line "$D/dylib.app"
check "no binary at all" 1 rig_build_prints_exit_line "$D/missing.app"

if [ "$BAD" -eq 0 ]; then echo "rig-lines-selftest: PASS, $N checks"; exit 0; fi
echo "rig-lines-selftest: FAIL, $BAD of $N checks"; exit 1
