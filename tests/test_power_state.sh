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

test_a_charge_limit_is_read_from_sysfs() {
    assert_file_contains "$POWER_STATE" 'charge_control_end_threshold' \
        "the kernel's end threshold is read"
    assert_file_contains "$POWER_STATE" 'charge_stop_threshold' \
        "drivers that name the limit stop are read too"
    assert_file_contains "$POWER_STATE" 'watchChanges: true' \
        "changes to the limit are picked up without a poll"
}

test_a_charge_limit_of_a_hundred_means_no_limit() {
    check_qml_function "only thresholds below full count as a charge limit" "$POWER_STATE" parseChargeLimit '
assert.strictEqual(parseChargeLimit("60\n"), 60);
assert.strictEqual(parseChargeLimit(" 80 "), 80);
assert.strictEqual(parseChargeLimit("100\n"), 0);
assert.strictEqual(parseChargeLimit("0\n"), 0);
assert.strictEqual(parseChargeLimit(""), 0);
assert.strictEqual(parseChargeLimit(null), 0);
assert.strictEqual(parseChargeLimit("garbage"), 0);'
}

test_the_battery_reads_as_charged_at_its_limit() {
    check_qml_function "the battery is charged once it reaches the set limit" "$POWER_STATE" chargeLimitReached '
assert.strictEqual(chargeLimitReached(0.6, 60), true);
assert.strictEqual(chargeLimitReached(0.61, 60), true);
assert.strictEqual(chargeLimitReached(0.54, 60), false);
assert.strictEqual(chargeLimitReached(0.99, 0), false);'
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
