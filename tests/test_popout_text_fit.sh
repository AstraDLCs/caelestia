#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BLUETOOTH="$REPO_ROOT/shell/modules/bar/popouts/Bluetooth.qml"
NIGHTLIGHT="$REPO_ROOT/shell/modules/bar/popouts/NightLight.qml"
NOTIFICATIONS="$REPO_ROOT/shell/modules/bar/popouts/Notifications.qml"
LOCKSTATUS="$REPO_ROOT/shell/modules/bar/popouts/LockStatus.qml"
WIRELESS_PASSWORD="$REPO_ROOT/shell/modules/bar/popouts/WirelessPassword.qml"

# Returns the StyledText block containing the given text. A multi-line child block
# (such as a `text:` object) is included because the closing brace must match the
# StyledText's own indentation.
styled_text_block() {
    awk -v needle="$2" '
        !capture && /^[ ]*StyledText \{$/ {
            match($0, /^ */)
            indent = RLENGTH
            block = $0 ORS
            capture = 1
            next
        }
        capture {
            block = block $0 ORS
            match($0, /^ */)
            if (RLENGTH == indent && $0 ~ /^ *\}$/) {
                if (index(block, needle) > 0)
                    printf "%s", block
                capture = 0
                block = ""
            }
        }
    ' "$1"
}

assert_text_fits() {
    local file="$1" needle="$2" description="$3" block
    block="$(styled_text_block "$file" "$needle")"
    assert_contains "$block" "$needle" "$description: the label is in the popout"
    assert_contains "$block" 'Layout.fillWidth: true' \
        "$description: a label wider than the fixed popout must be constrained by the layout instead of widening every row past the clip"
    assert_contains "$block" 'elide: Text.Elide' \
        "$description: and it must elide rather than push controls out of view"
}

test_the_bluetooth_device_summary_fits_the_card() {
    assert_text_fits "$BLUETOOTH" 'device%2 available' "Bluetooth device summary"
}

test_the_nightlight_temperature_labels_fit_the_popout() {
    assert_text_fits "$NIGHTLIGHT" 'Daylight Temperature' "Daylight temperature"
    assert_text_fits "$NIGHTLIGHT" 'Nightlight Temperature' "Nightlight temperature"
}

test_the_notifications_status_fits_the_card() {
    assert_text_fits "$NOTIFICATIONS" 'Notifications off' "Notifications status"
}

test_the_keyboard_lock_status_fits_the_card() {
    assert_text_fits "$LOCKSTATUS" 'Caps Lock enabled' "Caps Lock status"
    assert_text_fits "$LOCKSTATUS" 'Num Lock enabled' "Num Lock status"
}

test_the_wireless_network_name_fits_the_card() {
    assert_text_fits "$WIRELESS_PASSWORD" 'Network: %1' "Wireless network name"
}

run_tests
