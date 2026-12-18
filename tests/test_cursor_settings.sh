#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$REPO_ROOT/shell/plugin/src/Caelestia/Config/appearanceconfig.hpp"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/CursorPage.qml"
SERVICE="$REPO_ROOT/shell/services/Cursors.qml"
BRIDGE="$REPO_ROOT/shell/plugin/src/Caelestia/Services/cursorthemebridge.cpp"
SERVICES_CMAKE="$REPO_ROOT/shell/plugin/src/Caelestia/Services/CMakeLists.txt"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"
LOADER="$REPO_ROOT/shell/modules/ServiceLoader.qml"
INDEX="$REPO_ROOT/shell/modules/nexus/PageRowIndex.qml"
MENU_ITEM="$REPO_ROOT/shell/components/controls/MenuItem.qml"
MENU="$REPO_ROOT/shell/components/controls/Menu.qml"
SPLIT_BUTTON="$REPO_ROOT/shell/components/controls/SplitButton.qml"

test_the_theme_for_each_mode_is_a_setting() {
    local config
    config="$(cat "$CONFIG")"

    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(QString, cursorThemeLight' \
        "the light mode needs its own pointer theme"
    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(QString, cursorThemeDark' \
        "and so does dark mode"
    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(int, cursorSize' "with a size shared by both"
    assert_contains "$config" 'Breeze_Light' "the KDE Breeze Light theme is the default for light mode"
    assert_contains "$config" 'breeze_cursors' "and Breeze Dark for dark mode"
}

test_nexus_offers_the_theme_for_both_modes() {
    local page registry index

    page="$(cat "$PAGE")"
    registry="$(cat "$REGISTRY")"
    index="$(cat "$INDEX")"

    assert_contains "$page" 'title: qsTr("Cursor")' "the page has a title the registry can show"
    assert_contains "$page" 'label: qsTr("Light mode")' "one picker for light mode"
    assert_contains "$page" 'label: qsTr("Dark mode")' "one picker for dark mode"
    assert_contains "$page" 'settingKey: "cursorThemeLight"' \
        "a pick is saved to the light theme setting"
    assert_contains "$page" 'settingKey: "cursorThemeDark"' \
        "and a pick is saved to the dark theme setting"
    assert_contains "$page" 'preview: modelData.preview ?? ""' \
        "each entry carries the cursor preview into the selector"
    assert_contains "$registry" 'key: "cursor"' "the page is reachable from Nexus"
    assert_contains "$index" 'subPage: "cursor"' "and its rows are searchable"
}

test_menu_entries_show_the_cursor_preview() {
    local item menu button leading

    item="$(cat "$MENU_ITEM")"
    menu="$(cat "$MENU")"
    button="$(cat "$SPLIT_BUTTON")"
    leading="$(cat "$REPO_ROOT/shell/components/controls/MenuLeadingIcon.qml")"

    assert_contains "$item" 'property string preview' "a menu entry can carry a preview image"
    assert_contains "$menu" 'MenuLeadingIcon' \
        "the dropdown row uses the shared leading icon component"
    assert_contains "$leading" 'active: root.visible && root.preview.length > 0' \
        "and only loads the preview image when visible and provided"
    assert_contains "$leading" 'visible: root.preview.length === 0' \
        "and the icon only shows when there is no preview"
    assert_contains "$button" 'readonly property string preview: root.active?.preview ?? ""' \
        "the selected value shows the preview too"
}

test_the_bridge_builds_previews() {
    local bridge cmake

    bridge="$(cat "$BRIDGE")"
    cmake="$(cat "$SERVICES_CMAKE")"

    assert_contains "$bridge" 'CursorPreviewProvider' "the bridge serves cursor previews lazily via an image provider"
    assert_contains "$bridge" 'cursors_scalable' "preferring the scalable cursor asset"
    assert_contains "$bridge" 'XcursorFilenameLoadImage' "and falling back to the Xcursor bitmap"
    assert_contains "$bridge" 'image://cursor-preview/' "which the selector can load asynchronously"
    assert_contains "$cmake" 'X11::Xcursor' "the Xcursor library is linked for the bitmap previews"
}

test_the_service_follows_the_mode_in_effect() {
    local service loader

    service="$(cat "$SERVICE")"
    loader="$(cat "$LOADER")"

    assert_contains "$service" 'Colours.currentLight ? root.lightTheme : root.darkTheme' \
        "the theme picked is the one for the mode that is in effect"
    assert_contains "$service" 'CursorThemeBridge.apply(applied, root.size)' \
        "the bridge is handed the theme and the shared size"
    assert_contains "$service" 'Colours.schemeLoaded' \
        "the first apply waits for the scheme so light mode is not guessed as dark"
    assert_contains "$loader" 'Cursors;' "the service is created when the shell starts"
}

test_the_desktop_pointer_is_left_alone_until_configured() {
    local service

    service="$(cat "$SERVICE")"

    assert_contains "$service" 'root.appearance.overrides.includes("cursorThemeLight")' \
        "a light-mode cursor choice is what makes the shell manage the pointer"
    assert_contains "$service" 'root.appearance.overrides.includes("cursorThemeDark")' \
        "and so is a dark-mode one"
    assert_contains "$service" 'root.appearance.overrides.includes("cursorSize")' \
        "or a size choice"
    assert_contains "$service" 'if (!root.configured && root.appliedTheme.length === 0)' \
        "with nothing configured and nothing applied yet, the desktop pointer is not touched"
    assert_contains "$service" ': CursorThemeBridge.currentTheme' \
        "an unconfigured theme keeps the pointer the desktop already has, even when only the size changed"
    assert_contains "$service" ': CursorThemeBridge.currentSize' \
        "and an unconfigured size keeps the desktop's size when only the theme changed"
}

test_the_bridge_sets_kde_and_gtk() {
    local bridge

    bridge="$(cat "$BRIDGE")"

    assert_contains "$bridge" 'QStringLiteral("kcminputrc")' "KDE keeps the pointer theme there"
    assert_contains "$bridge" 'QStringLiteral("cursorTheme")' "the theme key is written"
    assert_contains "$bridge" 'QStringLiteral("cursorSize")' "and the size key"
    assert_contains "$bridge" 'org.kde.KGlobalSettings' "KWin is told to reload its cursors"
    assert_contains "$bridge" 'org.gnome.desktop.interface' "GTK applications get the same theme"
}

run_tests
