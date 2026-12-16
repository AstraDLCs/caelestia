#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APPMENU="$REPO_ROOT/shell/modules/bar/popouts/AppMenu.qml"
OPEN_APPS_MODEL="$REPO_ROOT/shell/modules/bar/popouts/appmenu/openApps.js"
OPEN_APPS_SECTION="$REPO_ROOT/shell/modules/bar/popouts/appmenu/OpenAppsSection.qml"
RECENTS_SECTION="$REPO_ROOT/shell/modules/bar/popouts/appmenu/RecentFilesSection.qml"
DOCK_MANAGER="$REPO_ROOT/shell/services/DockManager.qml"

have_node() {
    command -v node >/dev/null 2>&1
}

test_appmenu_uses_canonical_resolution_and_extracted_sections() {
    local lines

    assert_file_contains "$APPMENU" 'import "./appmenu"' "the popout imports its section components"
    assert_file_contains "$APPMENU" 'OpenAppsSection {' "open apps are rendered by their own section component"
    assert_file_contains "$APPMENU" 'RecentFilesSection {' "recent files are rendered by their own section component"
    assert_file_contains "$APPMENU" 'DockManager.appDescriptor(' "open apps resolve apps through the dock's canonical resolver"
    assert_file_not_contains "$APPMENU" 'DesktopEntries.heuristicLookup' "the popout does not reimplement app resolution"
    assert_file_contains "$DOCK_MANAGER" 'function appDescriptor(appClass: string, window: var): var' \
        "the shared app descriptor lives with the dock's app resolution"
    assert_file_exists "$OPEN_APPS_MODEL" "the grouping model is a separate module"
    assert_file_exists "$OPEN_APPS_SECTION" "the open apps view is a separate component"
    assert_file_exists "$RECENTS_SECTION" "the recents view is a separate component"

    lines="$(wc -l < "$APPMENU")"
    (( lines < 1000 )) || fail "AppMenu.qml must stay under 1000 lines (got $lines)"
}

test_open_apps_groups_by_shared_descriptor_and_prefers_focused_window() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_js "open apps group by key, sort by name, and focus the focused window" "$OPEN_APPS_MODEL" OpenApps '
const descriptors = new Map([
    ["org.foo", { key: "org.foo.desktop", name: "Foo", iconSource: "icon-foo", entry: { id: "org.foo.desktop" } }],
    ["org.bar", { key: "org.bar", name: "Bar", iconSource: "icon-bar", entry: null }]
]);
const describe = appClass => descriptors.get(appClass) || { key: appClass, name: appClass, iconSource: "", entry: null };
const windows = [
    { address: "z", class: "org.foo", focused: false },
    { address: "a", class: "org.foo", focused: true },
    { address: "m", class: "org.bar", focused: false },
    { address: "n", class: "org.bar", focused: false },
    { address: "x", class: "" },
    { address: "y", class: "xwaylandvideobridge" }
];
const groups = OpenApps.build(windows, describe, "org.foo.desktop");
assert.deepStrictEqual(groups.map(group => group.key), ["org.bar", "org.foo.desktop"]);
assert.strictEqual(groups[1].count, 2);
assert.strictEqual(groups[1].primaryAddress, "a");
assert.strictEqual(groups[1].isCurrent, true);
assert.strictEqual(groups[0].isCurrent, false);
assert.strictEqual(groups[1].iconSource, "icon-foo");
assert.strictEqual(groups[0].primaryAddress, "m");

const fallback = OpenApps.build([{ address: "z", class: "org.bar" }, { address: "a", class: "org.bar" }], describe, "other");
assert.strictEqual(fallback[0].primaryAddress, "a");
assert.strictEqual(fallback[0].isCurrent, false);
'
}

test_open_apps_merges_canonical_key_variants() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_js "windows whose classes resolve to the same entry share one group" "$OPEN_APPS_MODEL" OpenApps '
const info = { key: "foo.desktop", name: "Foo", iconSource: "foo-icon", entry: { id: "foo.desktop" } };
const describe = () => info;
const groups = OpenApps.build([
    { address: "b", class: "foo" },
    { address: "a", class: "foo.desktop" }
], describe, "FOO.DESKTOP");
assert.strictEqual(groups.length, 1);
assert.strictEqual(groups[0].count, 2);
assert.strictEqual(groups[0].primaryAddress, "a");
assert.strictEqual(groups[0].isCurrent, true);
'
}

run_tests
