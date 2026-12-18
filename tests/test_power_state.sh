#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POWER_STATE="$REPO_ROOT/shell/services/PowerState.qml"

test_a_draining_battery_means_no_power_is_coming_in() {
    check_qml_function "only a discharging battery is treated as running off the battery" "$POWER_STATE" hasPowerInput '
globalThis.UPowerDeviceState = {Unknown: 0, Charging: 1, Discharging: 2, Empty: 3, FullyCharged: 4, PendingCharge: 5};
assert.strictEqual(hasPowerInput(UPowerDeviceState.Discharging), false);
assert.strictEqual(hasPowerInput(UPowerDeviceState.Charging), true);
assert.strictEqual(hasPowerInput(UPowerDeviceState.FullyCharged), true);
assert.strictEqual(hasPowerInput(UPowerDeviceState.PendingCharge), true);'
}

test_upowers_own_on_battery_flag_is_not_trusted() {
    local hits
    hits="$(grep -rn 'UPower\.onBattery' "$REPO_ROOT/shell" || true)"
    assert_eq "" "$hits" "upower reports onBattery false while the battery is draining, so nothing should read that flag"
}

test_power_notifications_ignore_transient_state_changes() {
    local monitor="$REPO_ROOT/shell/modules/BatteryMonitor.qml"
    assert_file_contains "$monitor" 'property bool pendingOnBattery' \
        "a power change waits for the battery state to settle"
    assert_file_contains "$monitor" 'property bool notifiedOnBattery' \
        "only the settled state is announced"
    assert_file_contains "$monitor" 'powerChangeTimer.restart()' \
        "each transient state change restarts the debounce"
    assert_file_contains "$monitor" 'if (root.pendingOnBattery === root.notifiedOnBattery)' \
        "a flicker that returns to the previous state stays silent"
}

run_tests
