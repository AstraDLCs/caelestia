#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAV="$REPO_ROOT/shell/modules/nexus/navpane/NavLocations.qml"
CHECK="$REPO_ROOT/tools/check_nexus_page_titles.py"

test_every_card_names_the_page_it_opens() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not installed"
        return 0
    fi

    local output
    if ! output="$(cd "$REPO_ROOT" && python3 "$CHECK" 2>&1)"; then
        fail "a subcategory card and its page title disagree: $output"
    fi
}

test_the_overview_groups_pages_under_their_section() {
    assert_file_contains "$NAV" 'title: section.category.label' \
        "the overview should name the section each group of pages belongs to"
    assert_file_contains "$NAV" 'status: row.modelData.status' \
        "a page row should show the page's state, not a description of it"
}

test_a_long_page_can_scroll_clear_of_the_window_edge() {
    local page_base="$REPO_ROOT/shell/modules/nexus/common/PageBase.qml"
    assert_file_contains "$page_base" '+ Tokens.padding.large : height' \
        "the page needs trailing space so its last row is not cut in half"
    assert_file_contains "$page_base" 'y: flickable.visibleArea.yPosition * flickable.height' \
        "and a scrollbar so the page says it can scroll"
}

test_a_reset_is_hidden_until_it_has_something_to_do() {
    local reset="$REPO_ROOT/shell/components/controls/SettingResetButton.qml"
    assert_file_contains "$reset" 'opacity: root.dirty ? 1 : 0' \
        "a default row should not show a permanent reset icon"
    assert_file_contains "$reset" 'icon: "restore"' \
        "the reset icon should not look like reload"
    assert_file_contains "$reset" 'Accessible.name: qsTr("Reset to default")' \
        "and it needs a name for a screen reader"
    assert_file_not_contains "$reset" 'latched' \
        "returning a setting to its default must hide the reset icon again"
    assert_file_contains "$reset" 'SettingValue.same(root.current, root.fallback)' \
        "the reset icon follows the value, not the storage reference"
}

test_reset_compares_setting_values_by_content() {
    check_js "reset compares numbers, arrays and objects by value" \
        "$REPO_ROOT/shell/components/controls/settingvalue.js" SettingValue '
assert.strictEqual(SettingValue.same(1.0, 1.001), true, "small float drift stays equal");
assert.strictEqual(SettingValue.same(1.0, 1.2), false);
assert.strictEqual(SettingValue.same(["a", "b"], ["a", "b"]), true, "equal lists are not dirty by reference");
assert.strictEqual(SettingValue.same(["a", "b"], ["a", "c"]), false);
assert.strictEqual(SettingValue.same({ id: "wifi", enabled: true }, { id: "wifi", enabled: true }), true);
assert.strictEqual(SettingValue.same({ id: "wifi", enabled: true }, { id: "wifi", enabled: false }), false);
assert.strictEqual(SettingValue.same(null, undefined), true);
'
}

test_long_row_descriptions_wrap_instead_of_eliding() {
    local row="$REPO_ROOT/shell/components/controls/SettingsRow.qml"
    assert_file_contains "$row" 'wrapMode: root.wrapSubtext ? Text.Wrap : Text.NoWrap' \
        "every row's description wraps unless the row asks it not to"
    assert_file_contains "$row" 'property bool wrapSubtext: true' \
        "wrapping is the default, so a long description is never cut off"
}

test_the_notification_page_uses_the_same_words_as_its_card() {
    local prefs="$REPO_ROOT/shell/modules/nexus/pages/services/NotificationPreferencesPage.qml"
    assert_file_contains "$prefs" 'title: qsTr("Notification Behavior")' \
        "the content header matches the subcategory card"
    assert_file_contains "$prefs" 'text: qsTr("Open notifications expanded")' \
        "the toggle says what it expands"
    assert_file_contains "$prefs" 'title: qsTr("Behavior")' \
        "the behavior settings sit under their own section"
}

test_the_session_icon_fields_show_what_they_change() {
    local session="$REPO_ROOT/shell/modules/nexus/pages/SessionPage.qml"
    local list="$REPO_ROOT/shell/modules/nexus/common/SessionEntryList.qml"
    local add_btn="$REPO_ROOT/shell/modules/nexus/common/AddSessionEntryButton.qml"
    local field_row="$REPO_ROOT/shell/modules/nexus/common/FormTextFieldRow.qml"
    assert_file_contains "$session" 'SessionEntryList' \
        "session page embeds the reorderable entry list"
    assert_file_contains "$list" 'previewIcon: iconRow.field.text.length > 0 ? iconRow.field.text : "help"' \
        "the entry editor previews the Material icon live"
    assert_file_contains "$field_row" 'text: root.previewIcon.length > 0 ? root.previewIcon : "help"' \
        "FormTextFieldRow renders the live Material icon preview"
    assert_file_contains "$list" 'qsTr("Material icon name")' \
        "the icon field says what kind of name it wants"
    assert_file_contains "$add_btn" 'qsTr("Material icon name")' \
        "the add entry dialog also labels the icon field"
}

test_game_mode_uses_the_hyprland_fact_and_explains_kde() {
    local game="$REPO_ROOT/shell/modules/nexus/pages/services/GameModePage.qml"
    assert_file_contains "$game" 'visible: GameMode.onHyprland' \
        "the page uses the service's own compositor fact"
    assert_file_contains "$game" 'KDE desktop effects' \
        "KDE users get an explanation instead of an empty page"
}

test_the_picker_trigger_is_named_and_points_up() {
    local popup="$REPO_ROOT/shell/modules/nexus/common/BlobPopup.qml"
    assert_file_contains "$popup" 'Accessible.name: qsTr("Open picker")' \
        "the picker trigger is not an unnamed glyph"
    assert_file_contains "$popup" 'text: "expand_less"' \
        "the trigger points the way the popup opens"
}

run_tests
