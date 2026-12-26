# Shared reading of the lines the rig's apps print. Sourced (never run) by scripts/shot-mac.sh, scripts/shot-ios.sh and
# scripts/smoke-mac.sh; scripts/probes/rig-lines-selftest.sh runs every function here on the apps' own lines.
# No `set` options here: the caller's stay. Nothing in this file writes anything or starts a process but `strings`.

# The line the new Mac shell prints (through SmokeRun.emit) just before a smoke run quits the app itself: Shell2ReadyLine.cleanExit.
RIG_CLEAN_EXIT_LINE='smoke: exit clean'

# rig_ready_timed_out LINE: 0 when an `iter-launch: content-ready ...` line says the app's own wait for the screen timed out, so the screen
# is NOT the one asked for. The old shells print " timeout=25s"; the new shell prints " timeout=1" (Shell2ReadyLine.detail). Both carry " timeout=".
rig_ready_timed_out() { case "$1" in *" timeout="*) return 0 ;; esac; return 1; }

# rig_switch_value NAME ARG...: the argument after NAME (the first NAME), else status 1.
rig_switch_value() {
  local want="$1"; shift
  while [ $# -gt 1 ]; do [ "$1" = "$want" ] && { printf '%s' "$2"; return 0; }; shift; done
  return 1
}

# rig_new_shell ARG...: 0 when the launch will show the NEW shell. The new interface is the default (LaunchOptions, 26 Dec), so that is every
# launch except one whose first -IterShell value is `old` (any case); no -IterShell, a value this build does not know and -IterShell as the
# last word (no value) are the default too, as LaunchOptions reads them.
rig_new_shell() {
  local v; v="$(rig_switch_value -IterShell "$@")" || return 0
  [ "$(printf '%s' "$v" | tr 'A-Z' 'a-z')" != old ]
}

# rig_build_prints_exit_line APP: 0 when the render copy at APP contains the clean-exit line's text. The line is 17 bytes, so it is a C string in
# the binary (a Debug build keeps the code in Iter.debug.dylib); the ` timeout=1` marker is 10 bytes, which Swift stores inside the code, so it
# cannot be found this way: both lines come from the one file (Shell2ReadyLine.swift) and one commit, so the exit line stands for both.
# (grep -c, not -q: -q ends the pipe early and `set -o pipefail` then reports strings' SIGPIPE.)
rig_build_prints_exit_line() {
  local app="$1" f
  for f in "$app/Contents/MacOS/Iter" "$app/Contents/MacOS/Iter.debug.dylib"; do
    [ -e "$f" ] || continue
    [ "$(strings -a "$f" 2>/dev/null | grep -cF -- "$RIG_CLEAN_EXIT_LINE")" -gt 0 ] && return 0
  done
  return 1
}

# rig_exit_verdict NEW_SHELL BUILD_PRINTS EXIT_SEEN: what a smoke run that otherwise passed may say about its quit. Each argument is 1 or 0.
#   old-shell   the old shell prints no exit line, so there is nothing to require (not verified, and the run's verdict is unchanged)
#   verified    new shell, the line was printed after the ready line: the quit was the app's own
#   missing     new shell, this build prints the line and it was not printed: the app never reached its quit (a crash or a kill): a FAIL
#   unverified  new shell, this build prints no such line (it predates it): the clean exit is not verified: never a full pass
rig_exit_verdict() {
  local new="$1" prints="$2" seen="$3"
  if [ "$new" != 1 ]; then echo old-shell
  elif [ "$seen" = 1 ]; then echo verified
  elif [ "$prints" = 1 ]; then echo missing
  else echo unverified
  fi
}
