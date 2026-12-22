# The one-device rule for the scripts that boot a simulator (the lane allows exactly ONE device booted at any time). Sourced (never run) by
# scripts/test-ios.sh and scripts/shot-ios.sh; scripts/test-ios-package.sh has the same guard written inline. No `set` options here.

# rig_other_simulators_up UDID: one line "  <name> (<udid>, <state>)" for every simulator other than UDID whose state is not Shutdown,
# Shutting Down or Creating. Status 1 when the list cannot be read. ITER_SIMCTL_LIST_FILE (a file holding `simctl list devices -j`
# output) replaces the real list: for scripts/probes/rig-sim-selftest.sh only.
rig_other_simulators_up() {
  local udid="$1"
  { if [ -n "${ITER_SIMCTL_LIST_FILE:-}" ]; then cat "$ITER_SIMCTL_LIST_FILE"; else xcrun simctl list devices -j; fi; } | python3 -X utf8 -c '
import json,sys
for rid, ds in json.load(sys.stdin)["devices"].items():
    for d in ds:
        if d["udid"]!=sys.argv[1] and d["state"] not in ("Shutdown","Shutting Down","Creating"): print("  %s (%s, %s)" % (d.get("name"), d["udid"], d["state"]))' "$udid" 2>/dev/null
}

# rig_one_device_guard UDID: returns 0 when no other simulator is up. Otherwise it names each one on stderr and returns 2 (1 when the list cannot
# be read); the caller exits with that status before it boots or builds anything. It shuts nothing down.
rig_one_device_guard() {
  local udid="$1" up
  up="$(rig_other_simulators_up "$udid")" || { echo "Refusing $udid: could not read the simulator list (xcrun simctl list devices -j); nothing was booted or built" >&2; return 1; }
  if [ -n "$up" ]; then
    printf 'Refusing %s: another simulator is up, and only one may run at a time:\n%s\nThis script shuts nothing down: whoever booted each one listed shuts it down; then run this again.\n' "$udid" "$up" >&2
    return 2
  fi
  return 0
}
