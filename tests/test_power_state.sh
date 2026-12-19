#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POWER_STATE="$REPO_ROOT/shell/services/PowerState.qml"

test_a_draining_battery_means_no_power_is_coming_in() {
    check_qml_function "only charging states mean power is coming in" "$POWER_STATE" hasPowerInput '
globalThis.UPowerDeviceState = {Unknown: 0, Charging: 1, Discharging: 2, Empty: 3, FullyCharged: 4, PendingCharge: 5, PendingDischarge: 6};
assert.strictEqual(hasPowerInput(UPowerDeviceState.Discharging), false);
assert.strictEqual(hasPowerInput(UPowerDeviceState.Unknown), false);
assert.strictEqual(hasPowerInput(UPowerDeviceState.Empty), false);
assert.strictEqual(hasPowerInput(UPowerDeviceState.PendingDischarge), false);
assert.strictEqual(hasPowerInput(UPowerDeviceState.Charging), true);
assert.strictEqual(hasPowerInput(UPowerDeviceState.FullyCharged), true);
assert.strictEqual(hasPowerInput(UPowerDeviceState.PendingCharge), true);'
}

test_a_charge_limit_is_read_from_sysfs() {
    assert_file_contains "$POWER_STATE" 'charge_control_end_threshold' \
        "the kernel's end threshold is read"
    assert_file_contains "$POWER_STATE" 'charge_stop_threshold' \
        "drivers that name the limit stop are read too"
    assert_file_contains "$POWER_STATE" 'function onStateChanged' \
        "the limit is re-read on a state change because sysfs is not reliably watchable"
    assert_file_contains "$POWER_STATE" 'chargeControlEndFile.reload()' \
        "the state-change reload reaches the file view"
}

test_a_bare_native_path_is_looked_up_in_power_supply() {
    check_qml_function "a native path may be a full sysfs path or just the battery name" "$POWER_STATE" sysfsBatteryDir '
assert.strictEqual(sysfsBatteryDir("/sys/devices/LNXSYSTM:00/power_supply/BAT0"), "/sys/devices/LNXSYSTM:00/power_supply/BAT0");
assert.strictEqual(sysfsBatteryDir("BAT1"), "/sys/class/power_supply/BAT1");
assert.strictEqual(sysfsBatteryDir(""), "");'
    assert_file_contains "$POWER_STATE" 'UPower.devices.values.find(d => d.isLaptopBattery)' \
        "the laptop battery is found in the device list because displayDevice does not expose nativePath"
    assert_file_contains "$POWER_STATE" 'root.battery?.nativePath' \
        "the battery's own native path is what becomes its sysfs directory"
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
assert.strictEqual(chargeLimitReached(0.99, 0), false);
assert.strictEqual(chargeLimitReached(1, 60), false);'
}

test_the_battery_reports_one_canonical_state() {
    check_qml_function "charged, full, not charging, charging and discharging do not overlap" "$POWER_STATE" chargeStateFor '
globalThis.UPowerDeviceState = {Unknown: 0, Charging: 1, Discharging: 2, Empty: 3, FullyCharged: 4, PendingCharge: 5, PendingDischarge: 6};
globalThis.PowerState = {
    Unknown: 0, Discharging: 1, Charging: 2, NotCharging: 3, Charged: 4, Full: 5,
    hasPowerInput: s => s === UPowerDeviceState.Charging || s === UPowerDeviceState.FullyCharged || s === UPowerDeviceState.PendingCharge,
    chargeLimitReached: (p, l) => l > 0 && p < 1 && Math.round(p * 100) >= l
};
assert.strictEqual(chargeStateFor(false, UPowerDeviceState.Charging, 1, 0), PowerState.Unknown);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.Charging, 0.54, 0), PowerState.Charging);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.PendingCharge, 0.54, 60), PowerState.NotCharging);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.PendingCharge, 0.6, 60), PowerState.Charged);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.FullyCharged, 0.6, 0), PowerState.Charged);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.FullyCharged, 1, 60), PowerState.Full);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.Discharging, 0.6, 60), PowerState.Discharging);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.PendingDischarge, 0.6, 0), PowerState.Discharging);
assert.strictEqual(chargeStateFor(true, UPowerDeviceState.PendingCharge, 1, 0), PowerState.Full);'
}

test_the_battery_icons_use_the_charging_state() {
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/performance/PerfBattery.qml" \
        'Icons.getBatteryIcon(UPower.displayDevice.percentage, PowerState.charging)' \
        "the performance icon follows the canonical charging state"
    assert_file_contains "$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml" \
        'Icons.getBatteryIcon(UPower.displayDevice.percentage, PowerState.charging)' \
        "the bar icon follows the canonical charging state"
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

test_a_warn_level_that_sets_no_text_keeps_the_built_in_wording() {
    local monitor="$REPO_ROOT/shell/modules/BatteryMonitor.qml"
    assert_file_contains "$monitor" 'level.title || qsTr("Battery warning")' \
        "a warn level's title defaults to an empty string, which ?? would pass through blank"
    assert_file_contains "$monitor" 'level.message || qsTr("Battery level is low")' \
        "and the same for its message"
    assert_file_contains "$monitor" 'level.icon || "battery_android_alert"' \
        "and its glyph"
}

run_tests
