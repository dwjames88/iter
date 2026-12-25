# The one-device rule for the scripts that boot a simulator (the lane allows exactly ONE device booted at any time), and the sim.lock rule (RULES-W1 rule I).
# Sourced (never run) by every script that touches a device: test-ios.sh, test-ios-package.sh, shot-ios.sh, test-input-ios.sh, test-input-launch-ios.sh.
# Tests/Input/Tools/sim_guard_selftest.sh fails for any script under scripts/ with a device call and no `sim_lock_guard` before it. No `set` options here.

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

# sim_lock_guard: RULES-W1 rule I. No device is created, booted, shut down, installed to, launched on, terminated on, configured or recorded unless
# ~/Developer/claude/iter-rebuild/sim.lock/owner begins with the lane named in ITER_SIM_LANE (a hold script exports it). Otherwise: one line on stderr, exit 9, nothing touched.
# A lane that is only the start of the owner's first word does not match (the owner line is "<lane> <pid> <time> ...").
sim_lock_guard() {
  local lane="${ITER_SIM_LANE:-}" owner="$HOME/Developer/claude/iter-rebuild/sim.lock/owner" me="${ZSH_ARGZERO:-$0}"
  if [ -z "$lane" ] || ! head -1 "$owner" 2>/dev/null | grep -q "^$lane "; then
    echo "$(basename "$me"): refused: sim.lock does not name lane '${lane:-<ITER_SIM_LANE unset>}' (owner: $(head -1 "$owner" 2>/dev/null || echo none)); no device was touched (RULES-W1 rule I)" >&2
    exit 9
  fi
}
