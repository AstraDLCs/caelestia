#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$REPO_ROOT/shell/services/DeviceBatteries.qml"
BAR="$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml"
POPOUT="$REPO_ROOT/shell/modules/bar/popouts/PeripheralBattery.qml"
REGISTRY="$REPO_ROOT/shell/modules/bar/BarWidgets.qml"

SRC="$(cat "$SERVICE")"

test_a_device_that_stops_reporting_is_kept_for_a_moment() {
    assert_contains "$SRC" 'readonly property int grace: 120000' "a sleeping device keeps its icon for two minutes"
    assert_contains "$SRC" 'property var kept: []' "what it reported is kept beside the live list"
    assert_contains "$SRC" 'if (now - entry.goneAt > root.grace)' "and forgotten once the grace runs out"
    assert_contains "$SRC" 'onTriggered: root.refresh()' "a sweep picks up what comes and goes"
}

test_the_list_only_changes_when_a_device_does() {
    assert_contains "$SRC" 'if (!same)' "the list keeps its identity between sweeps, so the bar is not rebuilt on a timer"
    assert_contains "$SRC" 'store.batteries.length === next.length && next.every((d, i) => store.batteries[i].nativePath === d.nativePath' \
        "it is compared device by device before being written"
}

test_a_reading_that_is_already_going_cannot_win() {
    assert_contains "$SRC" 'if (device.percentage > 0)' "upower zeroes a device just before dropping it, so only a real reading is remembered"
    assert_contains "$SRC" 'store.lastSeen[d.nativePath] ?? root.snapshotOf(d)' "and the last real one is what the icon keeps showing"
}

test_a_device_is_named_by_its_own_glyph() {
    assert_contains "$SRC" 'case UPowerDeviceType.Mouse:' "a mouse is a mouse"
    assert_contains "$SRC" 'return "mouse";' "drawn as one"
    assert_contains "$SRC" 'device.type !== UPowerDeviceType.LinePower' "a charger is not a device battery"
    assert_contains "$SRC" 'device.isPresent' "and a device that is gone is not listed twice"
}

test_a_device_that_comes_back_under_a_new_path_is_still_one_device() {
    check_qml_function "a wireless device is the device it was, whatever path it wakes up under" "$SERVICE" identityOf '
const mouse = { model: "MX Master 3S", type: 5, nativePath: "hidpp_battery_79" };
const again = { model: "MX Master 3S", type: 5, nativePath: "hidpp_battery_80" };
const keyboard = { model: "MX Keys", type: 4, nativePath: "hidpp_battery_80" };
assert.strictEqual(identityOf(mouse), identityOf(again));
assert.notStrictEqual(identityOf(mouse), identityOf(keyboard));

const unnamed = { model: "", type: 5, nativePath: "hidpp_battery_79" };
const unnamedAgain = { model: "", type: 5, nativePath: "hidpp_battery_80" };
assert.strictEqual(identityOf(unnamed), identityOf(unnamedAgain));
assert.strictEqual(identityOf({ model: null, type: 5, nativePath: "hidpp_battery_81" }), identityOf(unnamed));'
}

test_what_is_kept_gives_way_to_the_live_device() {
    assert_contains "$SRC" 'listed.some(d => root.identityOf(d) === id)' \
        "the entry kept for a sleeping device is not drawn beside the device once it is back"
    assert_contains "$SRC" 'kept.some(k => root.identityOf(k) === id)' \
        "and a device kept twice is drawn once"
}

test_the_bar_draws_the_device_not_a_second_battery() {
    assert_contains "$(cat "$BAR")" 'text: DeviceBatteries.glyph(modelData.type)' "the bar's peripheral icon is the device's own glyph"
    assert_not_contains "$(cat "$BAR")" 'Icons.getBatteryIcon(modelData.percentage, false)' "a mouse's charge is not drawn as another battery"
    assert_contains "$(cat "$REGISTRY")" 'return DeviceBatteries.batteries.length > 0;' "the icon is offered while a device has something to say"
}

test_the_popout_can_build_its_rows() {
    local count
    count="$(grep -c 'required property var modelData' "$POPOUT")"

    assert_eq "1" "$count" "the delegate takes modelData and its icon reads it from the row: a second required one has nothing to fill it, and the row fails to build"
}

test_the_popout_reads_the_same_list() {
    assert_contains "$(cat "$POPOUT")" 'values: DeviceBatteries.batteries' "the popout and the bar agree on which devices exist"
    assert_contains "$(cat "$POPOUT")" 'text: DeviceBatteries.glyph(peripheralRow.modelData.type)' "and on what each one looks like"
}

run_tests
