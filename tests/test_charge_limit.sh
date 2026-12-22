#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$REPO_ROOT/shell/services/ChargeLimit.qml"
BATTERY="$REPO_ROOT/shell/modules/bar/popouts/Battery.qml"

test_the_upower_object_follows_the_native_path() {
    check_qml_function "the object path matches the one UPower computes" "$SERVICE" upowerDevicePath '
assert.strictEqual(upowerDevicePath("BAT1"), "/org/freedesktop/UPower/devices/battery_BAT1");
assert.strictEqual(upowerDevicePath("/sys/devices/x/power_supply/BAT0"), "/org/freedesktop/UPower/devices/battery_BAT0");
assert.strictEqual(upowerDevicePath("qcom-battmgr.a:b@c"), "/org/freedesktop/UPower/devices/battery_qcom_battmgrxaob_c");
assert.strictEqual(upowerDevicePath(""), "");'
}

test_only_a_battery_upower_can_limit_is_supported() {
    check_qml_function "the reply decides support, state and level" "$SERVICE" parseReply '
const reply = (s, e, l) => `{"type":"b","data":${s}}\n{"type":"b","data":${e}}\n{"type":"u","data":${l}}\n`;
assert.deepStrictEqual(parseReply(reply(true, true, 80)), {supported: true, enabled: true, level: 80});
assert.deepStrictEqual(parseReply(reply(false, false, 0)), {supported: false, enabled: false, level: 0});
assert.deepStrictEqual(parseReply(reply(true, false, 4294967295)), {supported: true, enabled: false, level: 0});
assert.deepStrictEqual(parseReply(""), {supported: false, enabled: false, level: 0});'
}

test_the_popout_only_offers_a_limit_the_machine_has() {
    assert_file_contains "$BATTERY" 'visible: ChargeLimit.supported' \
        "the row is hidden on a machine without a charge limit"
    assert_file_contains "$BATTERY" 'toggle.enabled: !ChargeLimit.busy' \
        "and cannot be pressed twice while a change is in flight"
}

run_tests
