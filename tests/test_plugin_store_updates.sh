#!/usr/bin/env bash
# suite: fast
#
# The plugin store is what tells a session that an installed plugin has a newer version,
# and what installs them. What is checked here is when it looks, what it says about what
# it found, and how a run that updates several plugins shares the one install process.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STORE="$REPO_ROOT/shell/services/PluginStore.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/PluginsPage.qml"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"
SHELL_ROOT="$REPO_ROOT/shell/shell.qml"

test_the_index_is_checked_without_the_settings_page() {
    local store
    store="$(cat "$STORE")"

    assert_contains "$store" 'Component.onCompleted: storeRoot.fetchIndex(storeRoot.branch, true)' \
        "the store has to look once the shell is up, not when the page that shows it is opened"
    assert_contains "$store" 'onTriggered: storeRoot.fetchIndex(storeRoot.branch, true)' \
        "and again on its own timer, so a session that stays open still hears about an update"
    assert_file_contains "$SHELL_ROOT" 'root._pluginStoreInit = PluginStore;' \
        "which only happens if the shell holds the store from startup"
}

test_a_background_failure_leaves_the_page_alone() {
    local store
    store="$(cat "$STORE")"

    assert_contains "$store" 'if (fetchProc.quiet)' \
        "a check nobody asked for must not open the store tab on an error banner"
}

test_only_new_updates_are_announced() {
    local store
    store="$(cat "$STORE")"

    assert_contains "$store" 'const fresh = updates.filter(id => previous.indexOf(id) === -1);' \
        "the same updates found again on the next check are not news"
}

test_update_all_installs_one_plugin_at_a_time() {
    local store
    store="$(cat "$STORE")"

    assert_contains "$store" 'function updateAll()' \
        "updating them all belongs to the store, not to the page"
    assert_contains "$store" 'if (storeRoot.updatingAll) {' \
        "the shared install process is handed the next plugin only once the last one finished"
    assert_contains "$store" 'storeRoot.startNextUpdate();' \
        "and a failed install must not strand the rest of the queue"
}

test_the_header_carries_the_update_all_button() {
    local page
    page="$(cat "$PAGE")"

    assert_contains "$page" 'onClicked: PluginStore.updateAll()' \
        "the header is where the button that updates them all belongs"
    assert_contains "$page" 'qsTr("Update all (%1)")' \
        "and it says how many plugins it is about to update"
}

test_the_branch_is_the_store_s() {
    local store page
    store="$(cat "$STORE")"
    page="$(cat "$PAGE")"

    assert_contains "$store" 'property string branch: "main"' \
        "the branch a check runs against belongs to the store"
    assert_not_contains "$page" 'storeBranch' \
        "so the page asks the store instead of keeping a second copy of it"
    assert_contains "$store" 'function rawBaseFor(branch): string' \
        "and so does the address its files are served from"
    assert_not_contains "$page" 'raw.githubusercontent.com' \
        "which no page spells out again"
}

test_browse_offers_only_what_is_not_installed() {
    local page
    page="$(cat "$PAGE")"

    assert_contains "$page" 'if (root.filter === 0)
            return [];
        const rows = [];
        for (const plugin of PluginLoader.plugins)' \
        "the installed list belongs to its own tab"
    assert_contains "$page" 'if (root.installedIds.indexOf(entry.id) !== -1)' \
        "and the catalogue leaves out what is already installed"
    assert_contains "$page" 'PluginLoader.plugins.map(plugin => plugin.id)' \
        "asking the loader what is installed, not a copy of it that a failed reload can leave stale"
    assert_contains "$page" 'PluginStore.storePlugins.filter(entry => root.installedIds.indexOf(entry.id) === -1).length' \
        "and counting the tab from that same list, not the store's total minus every installed plugin"
    assert_not_contains "$page" 'installedPluginIds' \
        "there is one answer to that question"
    assert_contains "$page" 'return Catalog.sort(Catalog.filter(out, root.activeChips), root.sort);' \
        "which the chips and the sort then narrow and order"
}

test_the_catalogue_can_be_searched_narrowed_and_sorted() {
    local page
    page="$(cat "$PAGE")"

    assert_contains "$page" 'Catalog.matches(entry, root.query)' \
        "search runs through the catalogue helper, over name, description, author, keywords and category"
    assert_contains "$page" 'const facets = Catalog.facets(PluginStore.storePlugins);' \
        "and the chips offered are the ones the catalogue actually uses"
    assert_contains "$page" 'onClicked: root.toggleChip(modelData.id)' \
        "a chip toggles rather than replaces the others"
    assert_contains "$page" 'root.sort = item.value;' \
        "and the sort menu sets the ordering the catalogue helper applies"
}

test_placeholders_cannot_outlive_the_rows() {
    local page
    page="$(cat "$PAGE")"

    assert_contains "$page" 'readonly property bool hasRows' \
        "the page knows whether it has anything to show"
    assert_contains "$page" 'readonly property bool pending: !root.hasRows && (!PluginLoader.loaded || PluginStore.loading)' \
        "and only draws placeholders while it has nothing"
    assert_contains "$page" 'model: root.pending && root.filter !== 0 ? (root.filter === 2 ? 2 : 3) : 0' \
        "so a reload following an update cannot leave them behind"
    assert_contains "$page" 'visible: root.pending && root.filter === 0' \
        "and Browse draws card-shaped placeholders in the grid it is about to fill"
}

test_a_reload_that_arrives_during_a_load_is_remembered() {
    local loader
    loader="$(cat "$REPO_ROOT/shell/services/PluginLoader.qml")"

    assert_contains "$loader" 'if (root._loading) {' \
        "a second load request used to be dropped, and the drop looked like a page that never finished loading"
    assert_contains "$loader" 'root._again = true;' \
        "it is remembered instead"
    assert_contains "$loader" 'root._again = false;
                root.loadPlugins();' \
        "and run once the load that was already going has finished"
    assert_contains "$loader" 'root._read(records);' \
        "the list and its manifests arrive in one read"
    assert_not_contains "$loader" 'Repeater' \
        "so nothing is left waiting on a per-file signal that may not arrive a second time"
}

test_an_update_keeps_the_answer_the_person_gave() {
    local store
    store="$(cat "$STORE")"

    assert_contains "$store" 'PluginLoader.addPluginToAvailable(installProc.pendingId);' \
        "an install hands the id over and lets the loader re-read the folder"
    assert_not_contains "$store" 'installedPluginIds' \
        "the store keeps no second record of what is installed"
    assert_contains "$store" 'if (installing) {' \
        "and a second install cannot start on top of the one running"
    assert_contains "$store" 'updateDone++;
        }' \
        "a queue entry that cannot start is counted and stepped over"
    assert_contains "$store" 'if (fetchProc.running)' \
        "asking for an index fetch twice at once is refused rather than left loading for ever"
    assert_contains "$store" 'Nothing to restart: a plugin installed this way lands switched off like any' \
        "installing from a link asks for no restart either: it lands switched off, and switching on is live"
}

test_the_store_index_is_kept_as_plain_objects() {
    local store page
    store="$(cat "$STORE")"
    page="$(cat "$PAGE")"

    assert_not_contains "$store" 'property ListModel storePlugins' \
        "a ListModel turns an array field of the index into a nested model, so a row read back has no length"
    assert_contains "$store" 'property var storePlugins: []' \
        "the index rows stay plain objects"
    assert_not_contains "$page" 'storePlugins.count' \
        "and the page reads them as a list"
    assert_contains "$page" 'storePlugins.length' \
        "not as a model"
}

test_plugins_are_a_root_category() {
    assert_eq 2 "$(grep -c 'key: "plugins"' "$REGISTRY")" \
        "the plugins page needs a category keyed plugins as well as the page itself"
}

run_tests
