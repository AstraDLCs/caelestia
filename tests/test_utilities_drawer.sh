#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WINDOW="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"
PANELS="$REPO_ROOT/shell/modules/drawers/Panels.qml"
NOTIFS="$REPO_ROOT/shell/modules/notifications/Content.qml"

test_the_window_takes_the_keyboard_from_the_panels_it_holds() {
    local panels window
    panels="$(cat "$PANELS")"
    window="$(cat "$WINDOW")"

    assert_contains "$panels" 'readonly property bool wantsKeyboard:' \
        "the panels are the ones that know whether any of them owns a text field"
    assert_contains "$panels" 'utilities.offsetScale < 1' \
        "the utilities drawer has to be in that answer too"
    assert_contains "$panels" 'The OSD is deliberately absent' \
        "and the exception has to be written down, or the next panel guesses"
    assert_contains "$window" 'readonly property bool wantsKeyboard: panels.wantsKeyboard' \
        "the window asks them instead of keeping its own list"
}

test_the_stack_takes_one_room_measurement() {
    local panels notifs
    panels="$(cat "$PANELS")"
    notifs="$(cat "$NOTIFS")"

    assert_contains "$panels" 'readonly property real notifRoom:' \
        "the panels are the only place that holds every panel in one coordinate space"
    assert_contains "$notifs" 'readonly property bool empty: list.count === 0' \
        "an empty stack is a state the stack itself names"
    assert_contains "$notifs" 'implicitHeight: root.empty ? 0 :' \
        "and while it is empty the stack collapses to nothing, rather than to its padding"
    assert_contains "$notifs" 'Math.min(root.contentHeight + root.padding + root.clampedPadding, root.room)' \
        "the stack clamps what it wants to the room it is given, and says both plainly"
    assert_not_contains "$notifs" 'osdPanel' \
        "it must not measure the panels itself"
    assert_not_contains "$notifs" 'utilitiesPanel' \
        "for any of them"
}

test_the_two_panels_are_kept_out_of_one_blob_once() {
    local window
    window="$(cat "$WINDOW")"

    assert_contains "$window" 'exclude: [utilsBg, popoutBg]' \
        "a notification background must not bridge into the drawer's behind it, or a popout over it"
    assert_not_contains "$window" 'notifsBg]' \
        "exclusion is symmetric, so one side saying it is enough"
}

test_a_centred_panel_keeps_out_of_the_side_column() {
    local panels
    panels="$(cat "$PANELS")"

    assert_contains "$panels" 'readonly property real sideColumnWidth:' \
        "the sidebar and the utilities drawer share one column, so its width is measured once"
    assert_contains "$panels" 'sidebar.width * (1 - sidebar.offsetScale)' \
        "and the column is only as wide as the part of it that is showing"
    assert_contains "$panels" 'Math.min(centred, parent.width - column - width - gap)' \
        "the dashboard is centred on the room the column leaves, or its right edge ends up under the cards"
}

test_a_popout_in_the_stack_s_corner_pushes_it_aside() {
    local panels
    panels="$(cat "$PANELS")"

    assert_contains "$panels" 'readonly property real notifPopoutInset:' \
        "the popout and the notification stack share a corner, so one of them has to give way"
    assert_contains "$panels" 'property real popoutInset: root.notifPopoutInset' \
        "the notification stack receives the measured popout clearance"
    assert_contains "$panels" 'return Math.max(0, parent.height - implicitHeight - popoutInset);' \
        "the stack sits above the menu the user just opened instead of over it"
    assert_contains "$panels" 'const corner = root.notifCornerRect;' \
        "measured from the corner, not from where the stack has been pushed to, or the two chase each other"
}

test_shell_health_is_available_from_the_quick_toggles() {
    local toggles="$REPO_ROOT/shell/modules/utilities/cards/Toggles.qml"
    local panel="$REPO_ROOT/shell/modules/nexus/pages/panels/UtilitiesPanel.qml"
    local migrations="$REPO_ROOT/shell/services/ConfigMigrations.qml"

    assert_file_contains "$toggles" 'id: "shellHealth"' \
        "Shell health is a built-in quick toggle"
    assert_file_contains "$toggles" 'roleValue: "shellHealth"' \
        "and the quick toggle row draws it"
    assert_file_contains "$toggles" 'initialPageIdx: "shellHealth"' \
        "clicking it opens the Shell health page"
    assert_file_contains "$panel" '{ id: "shellHealth", label: qsTr("Shell Health") }' \
        "the quick toggle settings can show, hide, and reorder it"
    assert_file_contains "$migrations" 'function migrateShellHealthQuickToggle(): void' \
        "existing quick toggle layouts are moved so Shell health is on the first page"
    assert_file_contains "$migrations" 'root.migrateShellHealthQuickToggle()' \
        "and the migration runs at startup"
}

run_tests
