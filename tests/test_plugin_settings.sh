#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOADER="$REPO_ROOT/shell/services/PluginLoader.qml"
MANIFEST="$REPO_ROOT/shell/modules/nexus/common/PluginManifest.js"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/PluginsPage.qml"
FORM="$REPO_ROOT/shell/modules/nexus/common/PluginSettingsForm.qml"
ROW="$REPO_ROOT/shell/modules/nexus/common/PluginSettingRow.qml"
NEXUS_STATE="$REPO_ROOT/shell/modules/nexus/NexusState.qml"
DETAIL="$REPO_ROOT/shell/modules/nexus/pages/plugins/PluginDetailPage.qml"
README="$REPO_ROOT/shell/modules/plugins/README.md"

# Prints the lookup out of the loader so the test drives the real implementation
# rather than a copy of it. QML closes its functions with an indented brace, so
# the helper for shell functions does not apply here.
extract_lookup() {
    python3 - "$LOADER" "$@" <<'PYEOF'
import re
import sys

text = open(sys.argv[1]).read()
out = []
for name in sys.argv[2:]:
    match = re.search(r"\n    function %s\((\w+)\)(?:: \w+)? \{\n(.*?)\n    \}\n" % name, text, re.S)
    if not match:
        sys.exit(1)
    out.append("function %s(%s) {\n%s\n}\n" % (name, match.group(1), match.group(2)))
sys.stdout.write("\n".join(out))
PYEOF
}

test_the_loader_keeps_a_count_the_plugin_list_can_carry() {
    local loader
    loader="$(cat "$LOADER")"

    assert_eq "$(grep -cF 'settingsCount: settings.length,' "$MANIFEST")" "1" \
        "one function reads every manifest, so the count is recorded once"
    assert_contains "$loader" 'function settingsSchemaFor(idOrName)' \
        "and the schema, which the model drops, should stay reachable through a lookup"
    assert_file_contains "$LOADER" 'plugin.id === idOrName || plugin.name === idOrName' \
        "the lookup should match the same id the settings form is opened with"
}

test_a_plugin_opens_its_own_settings_page() {
    assert_file_contains "$PAGE" 'onActivated: root.nState.openPluginDetail(modelData.id)' \
        "a row opens the page for the plugin it names"
    assert_file_contains "$NEXUS_STATE" 'function openPluginDetail(pluginId: string): void' \
        "which is a sub-page, so the back button comes back to the list"
    assert_file_contains "$DETAIL" 'PluginSettingsForm {' "the settings live on that page"
    assert_file_contains "$DETAIL" 'visible: root.installed && root.facts.settingsCount > 0' \
        "and only when the manifest declares any"
    assert_file_not_contains "$PAGE" 'settingsPopup' \
        "the list keeps no second way of opening them"
}
test_the_schema_lookup_finds_a_plugin_by_id_or_name() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    local body result
    body="$(extract_lookup pluginById settingsSchemaFor)" || {
        fail "the schema lookup could not be read out of the loader"
        return 0
    }

    result="$({
        printf 'const root = { plugins: [\n'
        printf '    { id: "alpha", name: "Alpha", settings: [{ id: "a" }, { id: "b" }] },\n'
        printf '    { name: "Beta", settings: [{ id: "c" }] },\n'
        printf '    { id: "gamma", name: "Gamma", settings: [] },\n'
        printf '] };\n'
        printf '%s\n' "$body"
        printf 'root.pluginById = pluginById;\n'
        cat <<'JSEOF'
console.log([
    settingsSchemaFor("alpha").length,
    settingsSchemaFor("Beta").length,
    settingsSchemaFor("Gamma").length,
    settingsSchemaFor("missing").length,
].join(" "));
JSEOF
    } | node -)"

    assert_eq "$result" "2 1 0 0" \
        "a plugin should be found by id or by name, and a manifest without settings should come back empty"
}
test_the_form_renders_every_type_a_manifest_can_declare() {
    local form row
    form="$(cat "$FORM")"
    row="$(cat "$ROW")"

    assert_contains "$row" 'visible: root.kind === "enum"' \
        "the choices should still be offered"
    assert_contains "$row" 'visible: root.kind === "toggle"' \
        "a switch should be drawn for a toggle"
    assert_contains "$row" 'visible: root.kind === "text"' \
        "a field for a text setting"
    assert_contains "$row" 'visible: root.kind === "number"' \
        "and a spinner for a number"
    assert_contains "$row" 'onTextEdited: root.edited(text)' \
        "a text field should write as it is typed, not when the page closes"
    assert_contains "$form" 'root.setValue(modelData.id' \
        "every row should store its value under the setting's own id"
    assert_contains "$form" 'root.valueOf(modelData.id' \
        "and read it back from the values the form keeps, so the row follows the change"
}

test_settings_sit_in_the_same_rows_as_the_rest_of_the_shell() {
    local row
    row="$(cat "$ROW")"

    assert_contains "$row" 'SettingsRow {' \
        "a setting is a SettingsRow, so it gets the card, the icon and the focus ring"
    assert_contains "$row" 'subtext: root.field.description ?? ""' \
        "the manifest's description is the row's second line"
    assert_contains "$row" 'icon: root.field.icon ?? ""' \
        "and its icon the row's icon"
    assert_contains "$row" 'customDef: root.defaultFor()' \
        "the row can put one setting back to the value the manifest declares"
    assert_contains "$row" 'toggled: root.current === modelData' \
        "the chosen choice is marked as chosen, not disabled"
}

test_a_setting_is_drawn_under_the_group_it_names() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    local result dir
    dir="$(new_tmpdir)"
    result="$({
        printf 'const Team = {};\n'
        sed -e '/^\.pragma library$/d' -e '/^\.import /d' "$MANIFEST"
        cat <<'JSEOF'
const groups = settingsByGroup([
    { id: "a", group: "General" },
    { id: "b", group: "Appearance" },
    { id: "c", group: "General" },
    { id: "d", group: "" },
]);
console.log(JSON.stringify(groups.map(group => [group.name, group.fields.map(field => field.id).join(",")])));
JSEOF
    } | node -)"

    assert_eq "$result" '[["General","a,c"],["Appearance","b"],["","d"]]' \
        "groups should follow the first field that named them, and keep declaration order inside"
}

test_a_dependent_setting_follows_its_toggle() {
    if ! command -v node >/dev/null 2>&1; then
        skip_test "node is not available"
        return 0
    fi

    local result
    result="$({
        printf 'const Team = {};\n'
        sed -e '/^\.pragma library$/d' -e '/^\.import /d' "$MANIFEST"
        cat <<'JSEOF'
const parent = { id: "banks", type: "toggle" };
const dependent = { id: "play", enabledWhen: "banks" };
const schema = [parent, dependent];
console.log([
    settingEnabled(parent, schema, { banks: false }),
    settingEnabled(dependent, schema, { banks: false }),
    settingEnabled(dependent, schema, { banks: true }),
    settingEnabled({ id: "bad", enabledWhen: "missing" }, schema, {})
].join(" "));
JSEOF
    } | node -)"
    assert_eq "$result" "true false true false" \
        "dependent settings follow the parent toggle and invalid references stay disabled"
    assert_file_contains "$FORM" 'enabled: Manifest.settingEnabled(modelData, root.schema, root.values)' \
        "the entire setting row and reset control follow the dependency"
}

test_settings_apply_without_a_button() {
    local form
    form="$(cat "$FORM")"

    assert_not_contains "$form" 'text: qsTr("Apply")' \
        "a setting should not wait for a button"
    assert_contains "$form" 'applyTimer.restart()' \
        "a change should schedule the write instead"
    assert_contains "$form" 'interval: 400' \
        "once, shortly after the last change rather than once per step"
    assert_contains "$form" 'Component.onDestruction: root.apply()' \
        "and before the page goes away"
    assert_contains "$form" 'PluginLoader.applySettings(root.pluginId)' \
        "the plugin is told to read the values back"
}

test_a_setting_change_loads_the_plugin_again() {
    local loader
    loader="$(cat "$LOADER")"

    assert_contains "$loader" 'root.reloadPlugin(plugin.id || plugin.name)' \
        "the plugin is loaded again under the id the lookups answer to"
    assert_not_contains "$loader" 'root.reloadPlugin(plugin);' \
        "not under its record, which no lookup matches - that is how a setting waited for a restart"
}

test_the_settings_schema_is_documented() {
    assert_file_contains "$README" '`toggle`, `text`, `number` or `enum`' \
        "the types a row can be should be documented"
    assert_file_contains "$README" '`Plugin_<plugin id>`' \
        "along with the category a plugin reads its values back from"
}

test_settings_are_read_back_as_the_types_they_were_declared() {
    local form
    form="$(cat "$FORM")"

    assert_contains "$form" 'pSettings.value(field.id, root.defaultFor(field))' \
        "a setting starts from the value the manifest declares"
    assert_contains "$form" 'value === true || value === "true"' \
        "and a stored toggle is read as a boolean, because Qt hands it back as text"
    assert_contains "$form" 'return Number(value)' \
        "a stored number as a number"
}

run_tests
