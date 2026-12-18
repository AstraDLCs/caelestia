#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$REPO_ROOT/shell/services/PerformancePresets.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/PerformancePage.qml"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"

test_the_page_is_reachable_from_appearance() {
    assert_file_contains "$REGISTRY" 'key: "performance"' \
        "Appearance should list the performance page"
    assert_file_contains "$REGISTRY" 'Component { PerformancePage {} }' \
        "the registry should open the performance page"
    assert_file_contains "$REGISTRY" '["performance", "preset", "graphics"' \
        "the page should be findable by searching for a preset"
}

test_there_are_two_fixed_presets() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not installed"
        return 0
    fi

    local output
    output="$(python3 - "$SERVICE" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()
block = text[text.index("readonly property var presets: [") : text.index("\n    ]", text.index("readonly property var presets: ["))]
print(",".join(re.findall(r'id: "([^"]+)"', block)))
PY
    )"
    assert_eq "quality,performance" "$output" \
        "the presets should be the two fixed ones"
}

test_every_preset_sets_every_controlled_setting() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not installed"
        return 0
    fi

    local output
    output="$(python3 - "$SERVICE" <<'PY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read()


def section(name):
    start = text.index(f"readonly property var {name}: [")
    end = text.index("\n    ]", start)
    return text[start:end]


settings = re.findall(r'id: "([^"]+)"', section("settings"))
presets = section("presets")
for chunk in re.split(r'\n        \{\n            id: "', presets)[1:]:
    preset_id = chunk.split('"')[0]
    values = chunk.split("values: {")[1].split("}")[0]
    keys = set(re.findall(r"(\w+):", values))
    missing = [name for name in settings if name not in keys]
    print(preset_id, ",".join(missing) if missing else "ok")
PY
    )"
    assert_eq "quality ok
performance ok" "$output" \
        "a preset that leaves a setting out would mix the old value into the new look"
}

test_the_widget_pause_setting_is_controlled_by_the_presets() {
    assert_file_contains "$PAGE" 'qsTr("Only run widgets when the desktop is visible")' \
        "the performance page should offer the desktop widget pause setting"
    assert_file_contains "$PAGE" 'GlobalConfig.background.onlyRunWidgetsWhenVisible = checked' \
        "toggling the setting should write the background option"
    assert_file_contains "$SERVICE" 'id: "onlyRunWidgetsWhenVisible"' \
        "the preset snapshot should include the widget pause setting"
    assert_file_contains "$SERVICE" 'onlyRunWidgetsWhenVisible: true' \
        "the performance preset should pause hidden desktop widgets"
    assert_file_contains "$SERVICE" 'onlyRunWidgetsWhenVisible: false' \
        "the quality preset should keep desktop widgets running"
}

test_applying_saves_the_previous_values_before_replacing_them() {
    assert_file_contains "$SERVICE" "if (!root.hasSnapshot)
            root.capture();" \
        "the first preset should capture the values it is about to replace"
    assert_file_contains "$SERVICE" "function capture" \
        "the capture should be a step of its own"
}

test_the_compositor_values_are_saved_before_they_are_written() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not installed"
        return 0
    fi

    local output
    output="$(python3 - "$SERVICE" <<'PY'
import sys

text = open(sys.argv[1], encoding="utf-8").read()
script = text[text.index("readonly property string systemScript"):]
guard = script.index('[ ! -e "$p" ]')
read = script.index("kreadconfig6")
write = script.index("kwriteconfig6")
print("saved" if guard < read < write else "overwrites")
PY
    )"
    assert_eq "saved" "$output" \
        "the compositor's previous blur and animation values must be read before they change"
}

test_game_mode_blocks_a_preset() {
    assert_file_contains "$SERVICE" "readonly property bool blocked: GameMode.enabled" \
        "Game Mode owns the same compositor switches"
    assert_file_contains "$SERVICE" "if (!preset || root.blocked)" \
        "a preset must not fight Game Mode for them"
    assert_file_contains "$PAGE" "visible: PerformancePresets.blocked" \
        "the page should say why the preset cannot be applied"
}

test_the_page_offers_the_way_back() {
    assert_file_contains "$PAGE" "Restore my settings" \
        "the page should offer the restore action"
    assert_file_contains "$PAGE" "visible: PerformancePresets.hasSnapshot" \
        "restore only makes sense after a preset saved the previous values"
    assert_file_contains "$PAGE" "PerformancePresets.restore()" \
        "the dialog should call the restore"
    assert_file_contains "$SERVICE" "storage.setText(\"{}\")" \
        "restoring should clear the saved values so there is nothing left to restore"
}

run_tests
