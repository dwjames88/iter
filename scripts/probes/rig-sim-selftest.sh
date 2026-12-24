#!/bin/bash
# The one-device guard of scripts/rig-sim.sh on stub simulator lists (ITER_SIMCTL_LIST_FILE replaces `xcrun simctl list devices -j`).
# It boots nothing and starts no simulator. Ends with "rig-sim-selftest: PASS, N checks" or "FAIL, k of N checks"; exit 0 only on PASS.
#   scripts/probes/rig-sim-selftest.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$ROOT/scripts/rig-sim.sh"
N=0; BAD=0
D="$(mktemp -d "${TMPDIR:-/tmp}/rig-sim.XXXXXX")" || exit 1
trap 'rm -rf "$D"' EXIT
OWN=AAAAAAAA-0000-0000-0000-000000000001; OTHER=BBBBBBBB-0000-0000-0000-000000000002
list() { # state of the other device
  printf '{"devices":{"com.apple.CoreSimulator.SimRuntime.iOS-26-5":[{"udid":"%s","name":"Iter Shots iPhone 26.5","state":"Booted"},{"udid":"%s","name":"Some Other iPhone","state":"%s"}]}}' "$OWN" "$OTHER" "$1"
}
expect() { # description, wanted status, the other device's state
  N=$((N + 1)); list "$3" > "$D/list.json"
  local out got; out="$(ITER_SIMCTL_LIST_FILE="$D/list.json" rig_one_device_guard "$OWN" 2>&1)"; got=$?
  if [ "$got" -ne "$2" ]; then BAD=$((BAD + 1)); echo "FAIL: $1 (status $got, wanted $2)"; return; fi
  if [ "$2" -eq 2 ]; then
    case "$out" in *"Some Other iPhone ($OTHER, $3)"*) ;; *) BAD=$((BAD + 1)); echo "FAIL: $1 (the refusal does not name the device and its state: $out)" ;; esac
  elif [ -n "$out" ]; then BAD=$((BAD + 1)); echo "FAIL: $1 (printed something: $out)"; fi
}
expect "another device Booted is refused" 2 Booted
expect "another device Booting is refused" 2 Booting
expect "another device in an unknown state is refused" 2 "Shutting Down Soon"
expect "another device Shutdown is fine" 0 Shutdown
expect "another device Shutting Down is fine" 0 "Shutting Down"
expect "another device Creating is fine" 0 Creating
# Only the run's own device is up: fine. An unreadable list: status 1, nothing else.
N=$((N + 1)); printf '{"devices":{"r":[{"udid":"%s","name":"Own","state":"Booted"}]}}' "$OWN" > "$D/own.json"
ITER_SIMCTL_LIST_FILE="$D/own.json" rig_one_device_guard "$OWN" >/dev/null 2>&1 || { BAD=$((BAD + 1)); echo "FAIL: only its own device up must pass"; }
N=$((N + 1)); echo "not json" > "$D/bad.json"
ITER_SIMCTL_LIST_FILE="$D/bad.json" rig_one_device_guard "$OWN" >/dev/null 2>&1; got=$?
[ "$got" -eq 1 ] || { BAD=$((BAD + 1)); echo "FAIL: an unreadable list is status 1 (got $got)"; }
if [ "$BAD" -eq 0 ]; then echo "rig-sim-selftest: PASS, $N checks"; exit 0; fi
echo "rig-sim-selftest: FAIL, $BAD of $N checks"; exit 1
