#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMON="$REPO_ROOT/shell/modules/nexus/common"
CAPS="$COMMON/PluginCapabilities.js"
MANIFEST="$COMMON/PluginManifest.js"
TEAM="$COMMON/PluginTeam.js"
LOADER="$REPO_ROOT/shell/services/PluginLoader.qml"
STORE="$REPO_ROOT/shell/services/PluginStore.qml"
API="$REPO_ROOT/shell/services/PluginApi.qml"
MENU="$REPO_ROOT/shell/services/MenuRegistry.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/PluginsPage.qml"
DETAIL="$REPO_ROOT/shell/modules/nexus/pages/plugins/PluginDetailPage.qml"
DIALOG="$COMMON/PluginConsentDialog.qml"
DESKTOP_MENU="$REPO_ROOT/shell/modules/background/DesktopContextMenu.qml"
LAUNCHER="$REPO_ROOT/shell/modules/launcher/AppList.qml"
LAUNCHER_ROW="$REPO_ROOT/shell/modules/launcher/items/PluginMenuRow.qml"
EDITOR="$REPO_ROOT/shell/modules/nexus/pages/desktop/ContextMenuPage.qml"
DOCS="$REPO_ROOT/shell/modules/plugins/README.md"

# Both modules are QML library scripts: the pragma and the QML-only import have to go before
# node will read them, and the capabilities module has to be handed in by name.
run_manifest() {
    local script="$1" out dir
    dir="$(new_tmpdir)"
    cat > "$dir/run.cjs" <<'NODE'
const fs = require("fs");
const assert = require("assert");

const load = (file, extra) => {
    const source = fs.readFileSync(file, "utf8")
        .replace(/^\.pragma library[^\n]*\n/, "")
        .replace(/^\.?import [^\n]*\n/gm, "");
    const names = [...source.matchAll(/^(?:function|var) (\w+)/gm)].map(match => match[1]);
    const injected = Object.keys(extra || {});
    return new Function(...injected, source + "\nreturn {" + names.join(",") + "};")(...injected.map(key => extra[key]));
};

const Capabilities = load(process.env.CAPS_FILE);
const Team = load(process.env.TEAM_FILE);
const Manifest = load(process.env.MANIFEST_FILE, { Capabilities, Team });
globalThis.Capabilities = Capabilities;
globalThis.Team = Team;
globalThis.Manifest = Manifest;

new Function("assert", process.env.TEST_SCRIPT)(assert);
console.log("ok");
NODE
    out="$(CAPS_FILE="$CAPS" TEAM_FILE="$TEAM" MANIFEST_FILE="$MANIFEST" TEST_SCRIPT="$script" node "$dir/run.cjs" 2>&1)"
    [[ "$out" == "ok" ]] || fail_with_output "the plugin manifest harness failed" "$out"
}

test_a_manifest_grants_only_what_this_shell_knows() {
    run_manifest '
const plugin = Manifest.normalize({
    id: "p", name: "P", path: "/plugins/p",
    capabilities: ["process", "network", "network", "teleport"]
}, "/plugins/p", "user", []);

assert.deepStrictEqual(plugin.capabilities, ["process", "network"], "known capabilities are kept once, in order");
assert.deepStrictEqual(plugin.unknownCapabilities, ["teleport"], "an unknown one is reported rather than silently dropped");
assert.strictEqual(plugin.granted.network, true);
assert.strictEqual(plugin.granted.teleport, undefined, "an unknown capability is never granted");
'

    run_manifest '
const plugin = Manifest.normalize({ id: "p", name: "P" }, "/plugins/p", "user", []);
assert.deepStrictEqual(plugin.capabilities, [], "a manifest that declares nothing declares nothing");
assert.strictEqual(Capabilities.declaresNothing(plugin.capabilities), true);
assert.strictEqual(Manifest.may(plugin, "files:write"), true, "and it is not pretending to be limited");
'

    run_manifest '
const plugin = Manifest.normalize({ id: "p", name: "P", capabilities: ["notify"] }, "/plugins/p", "user", []);
assert.strictEqual(Manifest.may(plugin, "notify"), true, "a declared capability is granted");
assert.strictEqual(Manifest.may(plugin, "process"), false, "and an undeclared one is not");
'
}

test_a_manifest_keeps_the_facts_the_detail_page_shows() {
    run_manifest '
const plugin = Manifest.normalize({
    id: "p", name: "P",
    category: "appearance",
    keywords: ["snow", 7, ""],
    license: "MIT",
    homepage: "https://example.invalid/p",
    repository: "https://github.com/example/p",
    screenshots: ["one.png", ""],
    "shell-compat": { min: "2.6.3" }
}, "/plugins/p", "user", []);

assert.strictEqual(plugin.category, "appearance", "the category the store groups by reaches the page");
assert.deepStrictEqual(plugin.keywords, ["snow"], "keywords keep the strings and drop the rest");
assert.strictEqual(plugin.license, "MIT");
assert.strictEqual(plugin.homepage, "https://example.invalid/p");
assert.strictEqual(plugin.repository, "https://github.com/example/p");
assert.deepStrictEqual(plugin.screenshots, ["one.png"], "screenshots are the paths the manifest names, not empty entries");
assert.strictEqual(plugin.shellCompat.min, "2.6.3");
assert.strictEqual(plugin.shellCompat.max, "", "a manifest that names no maximum is always compatible");
'

    run_manifest '
const plugin = Manifest.normalize({ id: "p", name: "P" }, "/plugins/p", "user", []);
assert.strictEqual(plugin.category, "", "a manifest written before categories existed still normalises");
assert.deepStrictEqual(plugin.keywords, []);
assert.deepStrictEqual(plugin.screenshots, []);
assert.deepStrictEqual(plugin.shellCompat, { min: "", max: "" }, "and has an empty compatibility answer rather than undefined");
'
}

test_a_store_row_is_the_same_record_as_an_installed_manifest() {
    run_manifest '
const manifest = {
    id: "p", name: "P", version: "1.0.0", category: "appearance", keywords: ["snow"],
    license: "MIT", homepage: "https://example.invalid/p", screenshots: ["one.png"],
    "shell-compat": { min: "2.6.3" }, capabilities: ["network"],
    author: { name: "ladybug", url: "https://github.com/ladybug-me" }
};
const installed = Manifest.normalize(manifest, "/plugins/p", "user", []);
const row = Manifest.fromIndex(Object.assign({ path: "plugins/p", updated: "2026-12-14T12:00:00Z" }, manifest));

const shared = ["id", "name", "version", "description", "type", "icon", "mediaurl", "keywords",
    "screenshots", "category", "license", "homepage", "repository", "authorName", "authorUrl",
    "authorHandle", "official", "restart", "settings", "capabilities", "unknownCapabilities",
    "shellCompat", "barWidgets", "backgroundWidgets", "menuItems"];
for (const field of shared)
    assert.deepStrictEqual(row[field], installed[field], "a store row answers " + field + " the way an installed manifest does");

assert.strictEqual(row.path, "plugins/p", "its path stays relative to the store");
assert.strictEqual(row.updated, "2026-12-14T12:00:00Z", "and the date it changed is the store own fact");
assert.strictEqual(row.enabled, false, "a plugin that is not installed is not switched on");
assert.strictEqual(row.barWidgets.length, 0, "and nothing in it links to a file that is not on disk yet");

assert.strictEqual(Manifest.fromIndex({ version: "1.0.0" }), null, "a row with no id or name is not a record");

const none = Manifest.blank();
assert.deepStrictEqual(none.capabilities, [], "the empty record a page reads has the same fields as a real one");
assert.strictEqual(none.type, "", "but claims no type of its own");
assert.strictEqual(none.shellCompat.min, "");
'

    assert_file_contains "$STORE" 'Manifest.fromIndex(' \
        "the store turns each row of the index into the record the pages read"
    assert_not_contains "$(cat "$STORE")" 'p.pluginId = p.id;' \
        "instead of patching the fields onto the row by hand"
}

test_a_manifest_may_name_its_author_as_a_string() {
    run_manifest '
const named = Manifest.normalize({ id: "p", name: "P", author: "0xSolanaceae" }, "/plugins/p", "user", []);
assert.strictEqual(named.authorName, "0xSolanaceae", "a bare author string is the name the page shows");
assert.strictEqual(named.authorHandle, "0xsolanaceae", "and the handle provenance is decided from");
assert.strictEqual(named.official, true, "so a maintainer who signed with a bare name still counts as one");

const stranger = Manifest.normalize({ id: "p", name: "P", author: "Alejandro Di Paola" }, "/plugins/p", "user", []);
assert.strictEqual(stranger.authorName, "Alejandro Di Paola");
assert.strictEqual(stranger.authorHandle, "", "a display name is not a handle");
assert.strictEqual(stranger.official, false);
'
}

test_a_menu_entry_has_to_say_what_it_does() {
    run_manifest '
const plugin = Manifest.normalize({
    id: "p", name: "P", capabilities: ["menu"],
    menuItems: [
        { id: "a", label: "Toggle Focus Mode", action: "focus.toggle", target: "desktop" },
        { id: "b", label: "Open Dashboard", action: "open.dashboard", target: "launcher" },
        { id: "c", label: "Both", action: "both.run", target: "both" },
        { id: "d", label: "No target", action: "x.run" },
        { id: "e", label: "No action" },
        { id: "f", label: "Bad target", action: "x.run", target: "everywhere" },
        { action: "x.run" }
    ]
}, "/plugins/p", "user", []);

assert.deepStrictEqual(plugin.menuItems.map(item => item.id), ["a", "b", "c", "d", "f"], "an entry without an action or an id is not an entry");
assert.strictEqual(plugin.menuItems[0].target, "desktop");
assert.strictEqual(plugin.menuItems[3].target, "desktop", "an unnamed target means the desktop menu");
assert.strictEqual(plugin.menuItems[4].target, "desktop", "and an invented one does too");
assert.deepStrictEqual(Manifest.menuItemsFor(plugin, "launcher").map(item => item.id), ["b", "c"], "both means both");
'
}

test_consent_is_remembered_against_the_capabilities_given() {
    assert_file_contains "$LOADER" 'function consentSignature(plugin): string' \
        "consent is remembered against a signature, not against the plugin alone"
    assert_file_contains "$LOADER" 'plugin.capabilities.slice().sort().join(",")' \
        "which is the set of capabilities it was given for"
    assert_file_contains "$LOADER" 'property var consented: []' "the answers are stored"
    assert_file_contains "$LOADER" 'function needsConsent(plugin): bool' "and asked for before turning one on"
    assert_file_contains "$LOADER" 'plugin.capabilities.length === 0' \
        "a plugin that declares nothing is not made to promise anything"
}

test_an_installed_plugin_lands_switched_off() {
    assert_file_contains "$LOADER" 'unpacking a plugin is not the same as agreeing to run it' \
        "installing is separated from running"
    assert_file_contains "$LOADER" 'Manifest.disabledAfterInstall(root.pluginSettings.disabledPlugins || [], id, known)' \
        "so a fresh install is recorded as disabled"
    assert_file_contains "$MANIFEST" 'if (known)
        return list;' \
        "while an update leaves the answer the person already gave alone"
}

test_turning_one_on_asks_first() {
    assert_file_contains "$DIALOG" 'NexusDialog {' "the question uses the frame every confirmation uses"
    assert_file_contains "$DIALOG" 'qsTr("Turn on %1?")' "and names what it is turning on"
    assert_file_contains "$DIALOG" 'PluginWords.capabilityDetail(' "listing what each capability means"
    assert_file_contains "$DIALOG" 'It runs inside the shell' "while saying what the declaration is worth"
    assert_file_contains "$DIALOG" 'PluginLoader.needsConsent(target)' \
        "the one place that switches a plugin on asks before it does"
    assert_file_contains "$DIALOG" 'PluginLoader.consent(root.plugin)' "and records the answer that was given"
    assert_file_contains "$PAGE" 'consentDialog.enableWithConsent(plugin)' "both pages turn a plugin on through it"
    assert_file_contains "$DETAIL" 'consentDialog.enableWithConsent(root.plugin)'
}

test_the_api_refuses_what_was_not_granted() {
    assert_file_contains "$API" 'function may(pluginId, capability): bool' "every call checks the grant"
    assert_file_contains "$API" 'without the", capability, "capability' "and says which one was missing"
    assert_file_contains "$API" 'if (!root.may(pluginId, "process"))' "running a command needs process"
    assert_file_contains "$API" 'if (!root.may(pluginId, "clipboard"))' "copying needs the clipboard"
    assert_file_contains "$API" 'if (!root.may(pluginId, "notify"))' "and a notification needs notify"
}

test_the_menu_registry_mirrors_the_widget_registries() {
    assert_file_contains "$MENU" 'pragma Singleton' "menu entries are a service singleton too"
    assert_file_contains "$MENU" 'function register(' "plugins register through register()"
    assert_file_contains "$MENU" 'function unregister(' "and drop out through unregister()"
    assert_file_contains "$MENU" 'function clear()' "a full reload clears the registry"
    assert_file_contains "$MENU" 'granted: granted' "an entry knows whether the plugin was allowed to add it"
    assert_file_contains "$LOADER" 'MenuRegistry.register(' "enabling a plugin registers its entries"
    assert_file_contains "$LOADER" 'MenuRegistry.unregister(' "and disabling it drops them"
    run_manifest '
const plugin = Manifest.normalize({
    id: "p", name: "P", capabilities: ["menu"],
    menuItems: [
        { id: "a", label: "Toggle Focus Mode.", action: "run" },
        { id: "b", label: "Open Dashboard...", action: "run" }
    ]
}, "/plugins/p", "user", []);
assert.strictEqual(plugin.menuItems[0].label, "Toggle Focus Mode", "a label is not a sentence, so it carries no full stop");
assert.strictEqual(plugin.menuItems[1].label, "Open Dashboard...", "an ellipsis says the entry opens something else, and is kept");
'
}

test_a_plugin_can_add_a_menu_entry() {
    assert_file_contains "$MANIFEST" 'function normalizeMenuItems(specs, base)' \
        "the manifest field is normalised with the others"
    assert_file_contains "$DOCS" '"menuItems"' "and documented"

    assert_file_contains "$DESKTOP_MENU" 'MenuRegistry.desktopItems' \
        "the right-click menu reads the registry"
    assert_file_contains "$DESKTOP_MENU" 'PluginLoader.invokeMenuItem' \
        "and runs an entry by asking the plugin for the function it named"
    assert_file_contains "$DESKTOP_MENU" 'item.enabled = entry.granted !== false' \
        "an entry the plugin was not granted is dimmed rather than dropped"

    assert_file_contains "$LAUNCHER" 'MenuRegistry.launcherItems' \
        "the launcher reads the same registry"
    assert_file_contains "$LAUNCHER" 'if (!item.granted)' \
        "and leaves out an entry that could not run"
    assert_file_contains "$LAUNCHER_ROW" 'PluginLoader.invokeMenuItem' \
        "running it goes through the same call"

    assert_file_contains "$EDITOR" 'qsTr("Plugin items")' \
        "the menu editor says which entries came from a plugin"
}

test_every_qml_file_uses_the_id_it_declares() {
    # A file that says `root.` (or `createObject(root)`) while its id is something else compiles,
    # passes every static check in this repo, and throws "root is not defined" once the shell loads.
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not available"
        return 0
    fi

    local out
    out="$(python3 - "$REPO_ROOT/shell" <<'PY'
import pathlib
import re
import sys

def unquoted(text):
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"(?m)//.*$", " ", text)
    text = re.sub(r"\"(?:\\.|[^\"\\])*\"", "''", text)
    return re.sub(r"'(?:\\.|[^'\\])*'", "''", text)

bad = []
for path in sorted(pathlib.Path(sys.argv[1]).rglob("*.qml")):
    body = unquoted(path.read_text(encoding="utf-8", errors="replace"))
    declared = set(re.findall(r"\bid:\s*(\w+)", body))
    declared |= set(re.findall(r"\bproperty\s+(?:alias\s+)?(?:[\w.]+\s+)?(\w+)", body))
    names = set(re.findall(r"(?<![\w.])[a-z]\w*(?:Root|Loader)\b(?!\s*\()", body))
    if re.search(r"(?<![\w.])root\b", body):
        names.add("root")
    for name in sorted(names - declared):
        bad.append(f"{path}: references '{name}' without declaring it as an id")
print("\n".join(bad))
PY
)"
    if [[ -n "${out//[$'\n']/}" ]]; then
        fail "a QML file references an id it never declares: $out"
    fi
}

test_provenance_is_decided_in_one_place() {
    run_manifest '
assert.strictEqual(Team.isOfficial("bundled", "", "Anyone", false), true, "what the shell ships is official");
assert.strictEqual(Team.isOfficial("user", "https://github.com/ladybug-me", "ladybug", false), true, "a maintainer handle from the author url is official");
assert.strictEqual(Team.isOfficial("user", "", "0xSolanaceae", false), true, "a bare handle in the name counts too");
assert.strictEqual(Team.isOfficial("user", "https://github.com/ladybug-me", "Someone", true), true, "and the index can say so on its own");
assert.strictEqual(Team.isOfficial("user", "https://github.com/stranger", "Alejandro Di Paola", false), false, "a display name is not a handle, so it is community");

const official = Team.mark(true);
const community = Team.mark(false);
assert.strictEqual(official.text, "Official");
assert.strictEqual(community.text, "Community");
assert.notStrictEqual(official.icon, community.icon, "the two markers are told apart by an icon, not only by colour");
assert.strictEqual(official.prominent, true, "and the official one carries the emphasis");
assert.ok(/maintainers/.test(official.detail), "the sentence says who made it");
assert.ok(/community contributor/.test(community.detail), "and does not claim more than that for the rest");
'

    run_manifest '
const plugin = Manifest.normalize({
    id: "p", name: "P", path: "/plugins/p",
    author: { name: "ladybug", url: "https://github.com/ladybug-me" }
}, "/plugins/p", "user", []);
assert.strictEqual(plugin.official, true, "a manifest carries the answer, so no page has to work it out");
assert.strictEqual(plugin.authorHandle, "ladybug-me", "and the handle it was decided from");
'
}

test_installing_leaves_it_off_but_updating_does_not() {
    run_manifest '
const fresh = Manifest.disabledAfterInstall([], "cat", false);
assert.deepStrictEqual(fresh, ["cat"], "a first install lands switched off");

const updated = Manifest.disabledAfterInstall(["other"], "cat", true);
assert.deepStrictEqual(updated, ["other"], "an update leaves the answer the person gave alone");

const already = Manifest.disabledAfterInstall(["cat"], "cat", false);
assert.deepStrictEqual(already, ["cat"], "and a plugin that was already off is not listed twice");

const original = ["a"];
Manifest.disabledAfterInstall(original, "b", false);
assert.deepStrictEqual(original, ["a"], "the list it was handed is not written to");
'
}

test_switching_a_plugin_on_or_off_never_asks_for_a_restart() {    local loader store detail
    loader="$(cat "$LOADER")"
    store="$(cat "$REPO_ROOT/shell/services/PluginStore.qml")"
    detail="$(cat "$DETAIL")"

    assert_not_contains "$loader" 'restartRequired' \
        "the loader should not be the thing that decides a restart is needed"
    assert_contains "$store" 'storeRoot.restartRequired = true' \
        "installing files is, because the compiled copies on disk changed"
    assert_contains "$loader" 'function reloadPlugin(idOrName): bool' \
        "reloading one plugin is its own action"
    assert_contains "$loader" 'function restartShell(): void' \
        "and picking up an edit needs the shell to compile it again"
    assert_contains "$loader" 'function reload(id: string): string' \
        "the reload is reachable without the page, for scripting and for tests"
    assert_contains "$detail" 'PluginLoader.restartShell()' \
        "the page offers it where the files are being edited"
    assert_contains "$detail" 'KWin effect' \
        "and says what a switch cannot do for a plugin the shell does not start"
}

test_a_store_asset_is_joined_to_the_path_it_came_from() {
    run_manifest '
const base = "https://example.invalid/plugins/cat";
assert.strictEqual(Manifest.iconUrl("icon.png", "", base), base + "/icon.png", "a relative store asset needs the slash the path does not carry");
assert.strictEqual(Manifest.mediaUrl("shot.png", "", base + "/"), base + "/shot.png", "and a base that already ends in one is not doubled");
assert.strictEqual(Manifest.iconUrl("icon.png", "/home/me/.config/caelestia/plugins/cat", ""), "file:///home/me/.config/caelestia/plugins/cat/icon.png", "an installed one is a file url");
assert.strictEqual(Manifest.iconUrl("extension", "", base), "", "and a ligature name is not a url at all");
'
}

test_an_update_to_a_running_plugin_asks_for_a_restart() {
    run_manifest '
assert.strictEqual(Manifest.restartAfterInstall(true, false), true,
    "an enabled plugin whose files were replaced needs the shell to compile them again");
assert.strictEqual(Manifest.restartAfterInstall(false, false), false,
    "a fresh install lands switched off, and nothing had compiled its files");
assert.strictEqual(Manifest.restartAfterInstall(false, true), true,
    "and a manifest that asks for a restart gets one");
'
    assert_file_contains "$STORE" 'Manifest.restartAfterInstall(' \
        "the store asks the rule rather than keeping a second copy of it"
}

test_every_word_on_screen_is_translatable() {
    local words="$COMMON/PluginWords.qml" id
    for id in $(grep -oE 'id: "[^"]+"' "$COMMON/PluginCapabilities.js" | cut -d'"' -f2); do
        assert_file_contains "$words" "case \"$id\":" "the capability $id has a translated label"
    done
    for id in $(sed -n '/^var categoryNames/,/^};/p' "$COMMON/PluginCatalog.js" | grep -oE '^ *[a-z]+:' | tr -d ' :'); do
        assert_file_contains "$words" "case \"$id\":" "the category $id has a translated name"
    done
    assert_file_contains "$words" 'qsTr("Official")' "the provenance marker is translated"
    assert_file_contains "$words" 'qsTr("Community")' "on both sides"
}

run_tests
