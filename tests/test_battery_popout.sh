#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BATTERY="$REPO_ROOT/shell/modules/bar/popouts/Battery.qml"
POPOUTS="$REPO_ROOT/shell/modules/bar/popouts/Content.qml"

SRC="$(cat "$BATTERY")"

test_the_popout_still_takes_what_the_bar_hands_it() {
    assert_contains "$SRC" 'required property PopoutState popouts' "the popout is opened with the bar's popout state"
    assert_contains "$SRC" 'property real scaleOffset: 1.0' "the wrapper binds the bar's scale"
    assert_contains "$SRC" 'property real fontScale: 1.0' "the wrapper binds the bar's font scale"
    assert_contains "$SRC" 'property bool _isSidebarOpen: false' "the wrapper says when the sidebar is open"
    assert_contains "$(cat "$POPOUTS")" 'source: "Battery.qml"' "the battery popout is still the one the bar opens"
}

test_plugged_in_turns_the_tank_green() {
    assert_contains "$SRC" 'readonly property bool pluggedIn: PowerState.pluggedIn' "plugged in is the machine's power state, which reads the battery rather than the charger"
    assert_contains "$SRC" 'fillColour: pluggedIn ? Colours.palette.m3success' "the fill is the success colour while plugged in"
    assert_contains "$SRC" 'trackColour: pluggedIn ? Colours.palette.m3successContainer' "the track is the success container while plugged in"
    assert_contains "$SRC" 'onFillText: pluggedIn ? Colours.palette.m3onSuccess' "the text over the fill is legible on it"
}

test_low_charge_turns_red_on_battery() {
    assert_contains "$SRC" 'readonly property real lowThreshold: 0.15' "the low threshold is 15 percent"
    assert_contains "$SRC" 'readonly property bool low: PowerState.onBattery && UPower.displayDevice.percentage <= lowThreshold' "only on battery power does a low charge count"
    assert_contains "$SRC" ': low ? Colours.palette.m3error : Colours.palette.m3secondary' "a low charge is the error colour, otherwise the secondary one"
}

test_the_pulse_only_runs_while_current_goes_in() {
    assert_contains "$SRC" 'readonly property bool charging: UPower.displayDevice.state === UPowerDeviceState.Charging' "charging is the state, not just being plugged in"
    assert_contains "$SRC" 'visible: root.charging' "the pulse is only drawn while charging"
    assert_contains "$SRC" 'readonly property bool shouldRun: root.charging && root.visible' "the pulse stops with the popout, and when the charge stops"
    assert_contains "$SRC" 'return Tokens.anim.durations.expressiveSlowEffects * 3 * Math.round(ratio * 4) / 4' "the sweep speed follows the charge rate, stepped so it does not wobble"
}

test_the_time_label_covers_every_state() {
    assert_contains "$SRC" 'readonly property bool atChargeLimit: PowerState.atChargeLimit' "the popout reads the limit from the power state"
    assert_contains "$SRC" 'return qsTr("Full");' "a full battery says so"
    assert_contains "$SRC" 'if (pluggedIn && atChargeLimit)' "a battery at its limit is checked before the time"
    assert_contains "$SRC" 'return qsTr("Charged");' "a battery stopped at its charge limit reads as charged"
    assert_contains "$SRC" 'return qsTr("Not charging");' "a plugged-in battery that is not charging says so"
    assert_contains "$SRC" '(PowerState.onBattery ? qsTr("%1 left") : qsTr("%1 to full")).arg(dur)' "the time reads as left or to full"
    assert_contains "$SRC" 'const secs = PowerState.onBattery ? dev.timeToEmpty : dev.timeToFull;' "each side counts the time that belongs to it"
}

test_the_clock_style_follows_the_shell() {
    assert_contains "$SRC" 'readonly property bool useClockTime: false' "the time left is the default"
    assert_contains "$SRC" 'clockFormat === "auto" ? Time.clockTime(end)' "auto follows the shell's clock setting"
    assert_contains "$SRC" 'end.toLocaleString(Time.locale, clockFormat === "12" ? "h:mm A" : "HH:mm")' "a fixed style is formatted in the shell's locale"
}

test_the_percentage_is_shown_to_one_decimal() {
    assert_file_contains "$REPO_ROOT/shell/utils/Strings.qml" 'function percentOne(val: var): string {' "the one-decimal percentage helper exists"
    assert_file_contains "$REPO_ROOT/shell/utils/Strings.qml" '((val ?? 0) * 100).toFixed(1)' "the helper keeps one decimal"
    assert_contains "$SRC" 'text: Strings.percentOne(UPower.displayDevice.percentage)' "the tank shows the charge with that helper"
}

run_tests
