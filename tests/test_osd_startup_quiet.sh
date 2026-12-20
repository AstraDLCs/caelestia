#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WRAPPER="$REPO_ROOT/shell/modules/osd/Wrapper.qml"

test_the_devices_reporting_their_state_does_not_open_the_osd() {
    local wrapper
    wrapper="$(cat "$WRAPPER")"

    assert_contains "$wrapper" 'if (root.readingsSettled)' \
        "only a reading taken after the devices settled is someone turning a dial"
    assert_contains "$wrapper" 'settleTimer.restart();' \
        "everything the devices say while they are still binding is their own state"
}

test_every_reading_goes_through_the_settle_gate() {
    local wrapper
    wrapper="$(cat "$WRAPPER")"

    assert_contains "$wrapper" 'function onVolumeChanged(): void {
            root.reportChange();' \
        "volume, mute, source and brightness all take the same path in"
    assert_contains "$wrapper" 'function onBrightnessChanged(): void {
            root.reportChange();' \
        "the backlight turning up at startup must not open the OSD either"
    assert_contains "$wrapper" 'root.refreshBrightness();

        if (root.readingsSettled)' \
        "the OSD still reads the new value, it just does not open for the first ones"
}

test_the_osd_opens_again_once_the_readings_stop() {
    local wrapper
    wrapper="$(cat "$WRAPPER")"

    assert_contains "$wrapper" 'onTriggered: root.readingsSettled = true' \
        "a quiet stretch after startup is what makes the OSD show changes again"
}

run_tests
