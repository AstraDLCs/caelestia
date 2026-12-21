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
    assert_contains "$panels" 'function windowCentredX(itemWidth: real): real' \
        "centred panels target the full window centre instead of shifting when bar or dock offsets change"
    assert_contains "$panels" 'root.rightMargin - root.leftMargin' \
        "windowCentredX compensates using the live animated side margins while clamping inside Panels"
    assert_contains "$panels" 'return root.clearSideColumnX(root.windowCentredX(width), width)' \
        "the centred launcher also clears the side column without shifting for bar/dock offsets"
    assert_contains "$panels" 'return root.clearSideColumnX(Math.max(0, Math.min(parent.width - width, root.osLogoPos.x - width / 2)), width);' \
        "horizontal OS-logo launcher positioning also clears the side column"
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
    local registry="$REPO_ROOT/shell/services/QuickToggleRegistry.qml"
    local migrations="$REPO_ROOT/shell/services/ConfigMigrations.qml"

    assert_file_contains "$registry" 'id: "shellHealth"' \
        "Shell health is a built-in quick toggle"
    assert_file_contains "$toggles" 'roleValue: "shellHealth"' \
        "and the quick toggle row draws it"
    assert_file_contains "$toggles" 'initialPageIdx: "shellHealth"' \
        "clicking it opens the Shell health page"
    assert_file_contains "$registry" 'label: qsTr("Shell health")' \
        "the registry names it once for the drawer and settings"
    assert_file_contains "$panel" 'values: QuickToggleRegistry.entries' \
        "the quick toggle settings can show, hide, and reorder every toggle"
    assert_file_contains "$panel" 'QuickToggleRegistry.move(from, to)' \
        "and its order comes from the same registry"
    assert_file_contains "$panel" 'leadingComponent: Component {' \
        "toggles are drawn with Material icons rather than an image source"
    assert_file_contains "$migrations" 'function migrateShellHealthQuickToggle(): void' \
        "existing quick toggle layouts are moved so Shell health is on the first page"
    assert_file_contains "$migrations" 'root.migrateShellHealthQuickToggle()' \
        "and the migration runs at startup"
}

test_every_drawer_toggle_is_in_the_catalog() {
    local toggles="$REPO_ROOT/shell/modules/utilities/cards/Toggles.qml"
    local registry="$REPO_ROOT/shell/services/QuickToggleRegistry.qml"
    local ids id

    ids="$(grep -oE 'roleValue: "[^"]+"' "$toggles" | sed -E 's/.*"([^"]+)"/\1/' | grep -v '^$' | sort -u)"
    assert_ne "" "$ids" "the drawer still declares its toggle delegates"
    while IFS= read -r id; do
        assert_file_contains "$registry" "id: \"$id\"" \
            "the catalog defines metadata for every toggle the drawer can draw"
    done <<< "$ids"
}

test_quick_toggles_have_one_catalog_and_no_custom_order_mode() {
    local toggles="$REPO_ROOT/shell/modules/utilities/cards/Toggles.qml"
    local panel="$REPO_ROOT/shell/modules/nexus/pages/panels/UtilitiesPanel.qml"
    local registry="$REPO_ROOT/shell/services/QuickToggleRegistry.qml"

    assert_file_contains "$registry" 'readonly property var catalog: [' \
        "every quick toggle is defined once"
    assert_file_contains "$registry" 'readonly property var visibleEntries:' \
        "the drawer reads the same effective list as settings"
    assert_file_contains "$registry" 'unavailableReason' \
        "unavailable toggles explain themselves in settings"
    assert_file_contains "$toggles" 'QuickToggleRegistry.visibleEntries' \
        "the drawer no longer parses its own list"
    assert_file_not_contains "$toggles" 'quickTogglesCustomOrder' \
        "the drawer does not need a custom-order mode"
    assert_file_not_contains "$panel" 'Custom order' \
        "settings always show the ordered list"
    assert_file_not_contains "$panel" 'quickTogglesCustomOrder' \
        "and no longer toggle a separate mode"
}

test_capture_and_lyrics_settings_reach_their_features() {
    local capture="$REPO_ROOT/shell/modules/utilities/cards/CaptureCard.qml"
    local shots="$REPO_ROOT/shell/modules/utilities/cards/ScreenshotList.qml"
    local recordings="$REPO_ROOT/shell/modules/utilities/cards/RecordingList.qml"
    local lyrics="$REPO_ROOT/shell/modules/background/DesktopLyrics.qml"
    local lock="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/LockScreenPage.qml"

    assert_file_contains "$capture" 'readonly property bool shotsAllowed: Config.bar.screencapture.showShots' \
        "screen capture button visibility is read where the capture buttons are drawn"
    assert_file_contains "$capture" 'readonly property bool recordAllowed: Config.bar.screencapture.showRecord' \
        "recording button visibility is read where the recording buttons are drawn"
    assert_file_contains "$shots" 'visible: !shot.confirming && Config.bar.screencapture.showFolders' \
        "screenshot folder shortcuts honour their setting"
    assert_file_contains "$recordings" 'visible: Config.bar.screencapture.showFolders' \
        "recording folder shortcuts honour their setting"
    assert_file_contains "$lyrics" 'readonly property bool gameModeHidden: GameMode.enabled && GlobalConfig.utilities.gameMode.disableDesktopLyrics' \
        "game mode can hide desktop lyrics"
    assert_file_not_contains "$lock" 'text: qsTr("Lock on startup")' \
        "the dead lock-on-startup toggle is removed"
}

test_open_capture_menu_keeps_utilities_drawer_open() {
    local capture="$REPO_ROOT/shell/modules/utilities/cards/CaptureCard.qml"
    local content="$REPO_ROOT/shell/modules/utilities/Content.qml"
    local wrapper="$REPO_ROOT/shell/modules/utilities/Wrapper.qml"
    local interactions="$REPO_ROOT/shell/modules/drawers/Interactions.qml"

    assert_file_contains "$capture" 'readonly property bool menuOpen: recordSplitBtn.expanded || shotSplitBtn.expanded' \
        "CaptureCard reports when either split-button dropdown menu is open"
    assert_file_contains "$content" 'readonly property bool menuOpen: capture.menuOpen' \
        "utilities Content forwards the capture menu state"
    assert_file_contains "$wrapper" 'readonly property bool menuOpen: (content.item as Content)?.menuOpen ?? false' \
        "utilities Wrapper exposes menuOpen safely while loading"
    assert_file_contains "$interactions" 'if (Config.utilities.showOnHover && !utilitiesShortcutActive && !panels.utilities.menuOpen)' \
        "leaving the window does not close utilities while its capture menu is open"
    assert_file_contains "$interactions" '(inUtilitiesArea || (root.visibilities.utilities && utilitiesMenuOpen))' \
        "moving onto an overflowing capture menu keeps hover-opened utilities open"
    assert_file_contains "$interactions" 'const stillInUtilitiesArea = utilitiesMenuOpen ||' \
        "moving onto an overflowing capture menu does not clear shortcut hover lock"
}

test_launcher_avatar_flips_below_when_top_lacks_room() {
    local panels content wrapper
    panels="$(cat "$REPO_ROOT/shell/modules/drawers/Panels.qml")"
    content="$(cat "$REPO_ROOT/shell/modules/launcher/Content.qml")"
    wrapper="$(cat "$REPO_ROOT/shell/modules/launcher/Wrapper.qml")"

    assert_contains "$panels" 'function settledLauncherY(itemHeight: real): real' \
        "settled launcher Y math should live in one helper"
    assert_contains "$panels" 'return roomAbove < halfAvatar && roomBelow > roomAbove;' \
        "avatar should flip below when top lacks half-avatar clearance and bottom has more room"
    assert_contains "$panels" 'y: launcher.avatarAtBottom' \
        "launcherAvatar backdrop should follow avatarAtBottom"
    assert_contains "$content" 'root.panels?.launcher?.avatarAtBottom' \
        "Content.topAnchored should follow avatarAtBottom"
    assert_not_contains "$(grep '^    implicitHeight:' "$REPO_ROOT/shell/modules/launcher/Content.qml")" 'topAnchored' \
        "Content.implicitHeight must not depend on topAnchored (avoids avatarAtBottom binding loop)"
    assert_contains "$wrapper" 'Math.round(Tokens.sizes.launcher.browseTileHeight * 1.3)' \
        "Wrapper.avatarSize should have a fallback before content.item mounts"
}

run_tests
