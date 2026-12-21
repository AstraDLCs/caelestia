#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEXUS="$REPO_ROOT/shell/modules/nexus"
SHELL="$REPO_ROOT/shell"

test_back_shortcut_is_a_configurable_keybind() {
    assert_file_contains "$SHELL/plugin/src/Caelestia/Config/keybindsdefaults.hpp" \
        'QStringLiteral("nexusBack"), QStringLiteral("Alt+Left")' \
        "the back binding should have a default in the keybind model"
    assert_file_contains "$SHELL/modules/Shortcuts.qml" 'name: "nexusBack"' \
        "the back binding should be registered as a shell shortcut"
    assert_file_contains "$SHELL/modules/Shortcuts.qml" 'enabled: WindowFactory.openWindowActive' \
        "the binding should only be grabbed while the settings window is focused"
    assert_file_contains "$SHELL/modules/Shortcuts.qml" 'WindowFactory.goBack()' \
        "the binding should ask the settings window to go back"
}

test_the_shortcut_only_closes_a_sub_page() {
    assert_file_contains "$NEXUS/Nexus.qml" 'Window.window.active' \
        "the settings window should report whether it is focused"
    assert_file_contains "$NEXUS/WindowFactory.qml" 'function goBack(): void' \
        "the settings window should expose a back action"
    assert_file_contains "$NEXUS/WindowFactory.qml" 'state.hasOpenPages' \
        "the back action should do nothing at the page root"
    assert_file_contains "$NEXUS/WindowFactory.qml" 'state.closeSubPage()' \
        "the back action should pop one sub-page"
}

test_mouse_back_button_triggers_go_back() {
    assert_file_contains "$NEXUS/Nexus.qml" 'acceptedButtons: Qt.BackButton' \
        "the nexus window should listen for the mouse back button"
    assert_file_contains "$NEXUS/Nexus.qml" 'WindowFactory.goBack()' \
        "the mouse back button should invoke WindowFactory.goBack"
}

test_the_shortcuts_page_lists_the_back_binding() {
    assert_file_contains "$NEXUS/pages/ShortcutManagerPage.qml" 'nexus.*' \
        "the shortcuts page should classify nexusBack as a shell shortcut"
}

test_clicking_a_location_returns_to_its_root_page() {
    assert_file_contains "$NEXUS/navpane/NavLocations.qml" 'root.nState.goToSubPage(row.pageIdx, row.pageKey)' \
        "a location click should go through goToSubPage, so the current page can reset too"
    assert_file_contains "$NEXUS/NexusState.qml" 'root.openPages = target === rootKey ? [] : [target]' \
        "resetting the current page should replace the whole stack in one write"
    assert_file_contains "$NEXUS/common/StackPage.qml" 'root.popToIndex(0, StackView.Immediate)' \
        "the stack view should drop every sub-page in one operation"
}

test_go_to_page_still_switches_pages() {
    assert_file_contains "$NEXUS/NexusState.qml" 'currentPageIdx = pageIdx' \
        "selecting another page should still change currentPageIdx"
}

test_a_search_result_for_the_main_page_returns_to_its_root() {
    assert_file_contains "$NEXUS/NexusState.qml" 'function goToPage(pageIdx: int)' \
        "goToPage should open the main page"
    assert_file_contains "$NEXUS/NexusState.qml" 'root.goTo(pageIdx, "");' \
        "through the same navigation the sub-page hits use"
    assert_file_contains "$NEXUS/NexusState.qml" 'root.goTo(pageIdx, pageKey);' \
        "so a main-page hit and a sub-page hit resolve the same way"
}

test_a_shortcut_without_a_key_keeps_its_default() {
    assert_file_contains "$SHELL/components/misc/CustomShortcut.qml" 'property var key' \
        "an unset key should stay undefined instead of defaulting to an empty string"
    assert_file_contains "$SHELL/components/misc/CustomShortcut.qml" 'when: root.key !== undefined' \
        "the key should only be assigned when a caller supplies one"
}

test_the_plugin_detail_page_is_a_sub_page_so_it_gets_a_back_button() {
    if ! grep -q 'key: "pluginDetail"' "$NEXUS/PageCompRegistry.qml"; then
        fail "the plugin detail page should still be registered"
        return
    fi
    assert_file_contains "$NEXUS/PageCompRegistry.qml" 'Page {' \
        "a Page block must exist"
    local is_subpage is_root_page
    is_subpage="$(grep -n -B1 'key: "pluginDetail"' "$NEXUS/PageCompRegistry.qml" | grep -cE '^\s*[0-9]+-\s*SubPage \{')"
    is_root_page="$(grep -n -B1 'key: "pluginDetail"' "$NEXUS/PageCompRegistry.qml" | grep -cE '^\s*[0-9]+-\s*Page \{')"
    assert_eq "1" "$is_subpage" "pluginDetail should be a SubPage so PageBase shows a back button"
    assert_eq "0" "$is_root_page" "pluginDetail must not be a top-level Page of the category"
    assert_file_contains "$NEXUS/PageCompRegistry.qml" 'key: "plugins"' \
        "the plugins page is the root it hangs off"
}

test_back_button_is_pinned_per_page_without_flicker() {
    local page_base stack_page
    page_base="$(cat "$NEXUS/common/PageBase.qml")"
    stack_page="$(cat "$NEXUS/common/StackPage.qml")"

    assert_contains "$page_base" 'property bool showBackButton: false' \
        "PageBase should keep back button state per page instance"
    assert_contains "$page_base" 'active: root.isSubPage && root.showBackButton' \
        "back button should not depend on live global openPages state"
    assert_not_contains "$page_base" 'asynchronous: true' \
        "back button loader must be synchronous to avoid pop-in flicker"
    assert_contains "$page_base" 'root.StackView.status !== StackView.Active' \
        "back button should ignore extra clicks while exiting"
    assert_contains "$stack_page" 'showBackButton: !PageCompRegistry.isRootPage(root.pageIdx, target)' \
        "StackPage should stamp showBackButton when pushing or replacing a page"
}

run_tests
