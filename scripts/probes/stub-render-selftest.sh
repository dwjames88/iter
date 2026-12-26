#!/bin/bash
# The verdicts of scripts/smoke-mac.sh and scripts/bench-launch.sh on every case, with a STAND-IN for the render copy (scripts/probes/stub/stub-render.c)
# that prints the lines a render copy prints and does nothing else: no app of this project is launched, nothing is drawn, no store is opened.
#   scripts/probes/stub-render-selftest.sh [smoke|bench]
# It compiles the stub twice with `cc` (one second each) into build/rig3/stub/, launches it with `open -g -j -n` like smoke-mac.sh does, and
# compares each run's exit status and printed verdict with what it must be. It writes a fake crash report only into a folder it made under build/.
# Run it inside a simulator-kind lane hold (it launches processes). Ends with "stub-render-selftest: PASS, N scenarios" or "FAIL, k of N"; exit 0 only on PASS.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
WHICH="${1:-all}"
S="$ROOT/build/rig3/stub"; mkdir -p "$S"
make_app() { # name, extra cc flags
  local app="$S/$1/Iter.app"; rm -rf "$S/$1"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cc -O0 $2 -o "$app/Contents/MacOS/Iter" "$ROOT/scripts/probes/stub/stub-render.c" || { echo "stub-render-selftest: cc failed"; exit 1; }
  cat > "$app/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.dwjames.iter.render</string><key>CFBundleExecutable</key><string>Iter</string>
<key>CFBundleName</key><string>IterStub</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>
PL
  echo "$app"
}
WITH="$(make_app with -DWITH_MARKER)"; WITHOUT="$(make_app without "")"
REPORTS="$S/reports"; rm -rf "$REPORTS"; mkdir -p "$REPORTS"
export ITER_SMOKE_REPORTS_DIR="$REPORTS"
N=0; BAD=0
scenario() { # description, app, mode, wanted exit, wanted text, script and its arguments...
  local what="$1" app="$2" mode="$3" want="$4" text="$5"; shift 5
  N=$((N + 1)); printf '%s\n%s\n' "$mode" "$REPORTS" > "$app/Contents/Resources/mode"; rm -f "$REPORTS"/*.ips
  local out rc; out="$(ITER_OUT="$app" "$@" 2>&1)"; rc=$?
  if [ "$rc" -ne "$want" ] || ! printf '%s' "$out" | grep -qF -- "$text"; then
    BAD=$((BAD + 1)); echo "FAIL: $what (exit $rc, wanted $want; wanted the text \"$text\")"; printf '%s\n' "$out" | tail -8 | sed 's/^/    /'
  else echo "ok: $what (exit $rc; \"$text\")"; fi
}
smoke() { echo scripts/smoke-mac.sh --no-build --timeout 20 -- -IterSmokeQuitAfter 4 "$@"; }
if [ "$WHICH" = all ] || [ "$WHICH" = smoke ]; then
  scenario "new shell, exit line printed after the ready line"            "$WITH"    clean     0 "Clean exit: verified"             $(smoke -IterShell new)
  scenario "new shell, this build prints the line and it never came"      "$WITH"    noexit    1 "Clean exit: MISSING"              $(smoke -IterShell new)
  scenario "new shell, a build that predates the line"                    "$WITHOUT" noexit    3 "SMOKE NOT VERIFIED"               $(smoke -IterShell new)
  scenario "  ...and says the ready line is not verified"                 "$WITHOUT" noexit    3 "Ready: not verified (no timeout marker in this build)" $(smoke -IterShell new)
  scenario "new shell's timed-out ready line (timeout=1) is refused"      "$WITH"    timeout   1 "Screen never ready"               $(smoke -IterShell new)
  scenario "old shells' timed-out ready line (timeout=25s) is refused"    "$WITH"    timeout25 1 "Screen never ready"               $(smoke -IterShell old)
  scenario "old shell: no exit line to require, the verdict is unchanged" "$WITHOUT" noexit    0 "Clean exit: not verified (the old shell" $(smoke -IterShell old)
  scenario "old shell: still SMOKE PASS"                                  "$WITHOUT" noexit    0 "SMOKE PASS"                       $(smoke -IterShell old)
  scenario "gone long before the quit time is an early exit"              "$WITH"    early     1 "Early exit"                       $(smoke -IterShell new)
  scenario "a crash report written 2 s after the app is gone is waited for" "$WITH"  latecrash 1 "Crash report:"                    $(smoke -IterShell old)
  scenario "  ...and without the wait it is missed (the old behaviour)"   "$WITH"    latecrash 0 "SMOKE PASS"                       env ITER_SMOKE_CRASH_WAIT=0 $(smoke -IterShell old)
fi
bench() { echo scripts/bench-launch.sh -n 2 --no-build --debug "$@"; }
if [ "$WHICH" = all ] || [ "$WHICH" = bench ]; then
  scenario "bench-launch: every launch prints its three lines"            "$WITH"    clean     0 "bench-launch: OK"                 $(bench)
  scenario "bench-launch: a launch with no content-ready line"            "$WITH"    nolines   1 "bench-launch: FAIL"               $(bench)
  scenario "bench-launch: content-ready that timed out is not a sample"   "$WITH"    timeout   1 "own wait timed out"               $(bench)
fi
if [ "$BAD" -eq 0 ]; then echo "stub-render-selftest: PASS, $N scenarios"; exit 0; fi
echo "stub-render-selftest: FAIL, $BAD of $N scenarios"; exit 1
