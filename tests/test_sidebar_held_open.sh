#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VISIBILITIES="$REPO_ROOT/shell/components/DrawerVisibilities.qml"
INTERACTIONS="$REPO_ROOT/shell/modules/drawers/Interactions.qml"
STATUS_ICON="$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml"

test_the_notification_icon_opens_the_sidebar_for_the_click() {
    local icon
    icon="$(cat "$STATUS_ICON")"

    assert_contains "$icon" 'vis.sidebarHeld = vis.sidebar' \
        "clicking the bell must hold the sidebar open instead of leaving it to the pointer"
}

test_the_pointer_does_not_close_a_sidebar_a_click_opened() {
    local interactions
    interactions="$(cat "$INTERACTIONS")"

    assert_contains "$interactions" '!sidebarShortcutActive && !Visibilities.sidebarPinned && !visibilities.sidebarHeld' \
        "the pointer leaving the drawer must not take a held sidebar with it"
    assert_contains "$interactions" '!pressed && !Visibilities.sidebarPinned && !visibilities.sidebarHeld' \
        "nor must crossing beside it on the way out"
}

test_the_hold_ends_with_the_sidebar() {
    local visibilities
    visibilities="$(cat "$VISIBILITIES")"

    assert_contains "$visibilities" 'property bool sidebarHeld' \
        "the hold is a state of the sidebar, one per screen"
    assert_contains "$visibilities" 'sidebarHeld = false' \
        "a closed sidebar is not held, or the pointer could never close the next one"
}

run_tests
