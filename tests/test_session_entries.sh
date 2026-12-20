#!/usr/bin/env bash
# suite: fast
# Verify predefined session commands, default entries, dynamic drawer rendering, and Nexus editor.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_HPP="$REPO_ROOT/shell/plugin/src/Caelestia/Config/sessionconfig.hpp"
SESSION_CONTENT="$REPO_ROOT/shell/modules/session/Content.qml"
LAUNCHER_CONTENT="$REPO_ROOT/shell/modules/launcher/Content.qml"
MEDIA_VIEW="$REPO_ROOT/shell/components/images/MediaView.qml"
SESSION_PAGE="$REPO_ROOT/shell/modules/nexus/pages/SessionPage.qml"
ENTRY_LIST="$REPO_ROOT/shell/modules/nexus/common/SessionEntryList.qml"
ADD_BTN="$REPO_ROOT/shell/modules/nexus/common/AddSessionEntryButton.qml"

test_predefined_session_commands_and_default_five_entries() {
    for key in logout reboot shutdown sleep hibernate lock changeUser; do
        assert_file_contains "$CONFIG_HPP" "$key" \
            "SessionConfig defines predefined command/icon key $key"
    done

    assert_file_contains "$CONFIG_HPP" "CONFIG_LIST(SessionEntryList, entries" \
        "SessionConfig exposes dynamic entries list"
    assert_file_contains "$CONFIG_HPP" '{ u"id"_s, u"sleep"_s }' \
        "default session entries use sleep instead of hibernate"
    assert_file_contains "$CONFIG_HPP" '{ u"id"_s, u"gif"_s }' \
        "default session entries include the media slot"
    assert_file_contains "$CONFIG_HPP" "bool syncJson(" \
        "SessionCommands preserves predefined shell commands against legacy JSON overrides"
    assert_file_contains "$CONFIG_HPP" "org.freedesktop.DisplayManager.Seat.SwitchToGreeter" \
        "changeUser command uses DisplayManager SwitchToGreeter on Plasma 6 / SDDM"
}

test_launcher_uses_session_commands() {
    assert_file_contains "$LAUNCHER_CONTENT" "Config.session.commands.logout" \
        "Launcher Log Out action uses Config.session.commands.logout"
    assert_file_contains "$LAUNCHER_CONTENT" "Config.session.commands.sleep" \
        "Launcher Sleep action uses Config.session.commands.sleep"
    assert_file_contains "$LAUNCHER_CONTENT" "Config.session.commands.reboot" \
        "Launcher Restart action uses Config.session.commands.reboot"
    assert_file_contains "$LAUNCHER_CONTENT" "Config.session.commands.shutdown" \
        "Launcher Shut Down action uses Config.session.commands.shutdown"
}

test_session_drawer_renders_dynamic_entries_and_all_media() {
    assert_file_contains "$SESSION_CONTENT" "model: Config.session.entries.values" \
        "Session drawer repeats over dynamic Config.session.entries"
    assert_file_contains "$SESSION_CONTENT" "MediaView" \
        "Session drawer renders media slots via MediaView"
    assert_file_contains "$MEDIA_VIEW" "Images.isVideo" \
        "MediaView detects video files"
    assert_file_contains "$MEDIA_VIEW" "LazyVideo" \
        "MediaView supports video playback via lazy LazyVideo"
    assert_file_contains "$REPO_ROOT/shell/components/images/LoopingVideo.qml" "MediaPlayer" \
        "LoopingVideo provides MediaPlayer for LazyVideo"
}

test_the_dinosaur_session_entry_has_no_caption() {
    assert_contains "$(cat "$SESSION_CONTENT")" 'visible: !mediaItem.useDino' \
        "the Caelestia mode dinosaur must not keep the session animation label underneath it"
    assert_file_contains "$SESSION_CONTENT" 'visible: !mediaItem.useDino && mediaItem.hasCustomLabel' \
        "session media entries hide the default Session animation label"
}

test_nexus_session_page_supports_rearrange_media_and_add_remove() {
    assert_file_contains "$SESSION_PAGE" "GlobalConfig.session.entries.move(from, to)" \
        "SessionPage supports rearranging entries"
    assert_file_contains "$SESSION_PAGE" "GlobalConfig.session.entries.remove(index)" \
        "SessionPage supports removing entries"
    assert_file_contains "$SESSION_PAGE" "GlobalConfig.session.entries.insert" \
        "SessionPage supports adding predefined, custom, and media entries"
    assert_file_contains "$ENTRY_LIST" "visible: !editorHost.isPredefined" \
        "predefined entry commands stay locked while custom entry commands are editable"
    assert_file_contains "$ENTRY_LIST" "Images.validImageExtensions.concat(Images.validVideoExtensions)" \
        "media picker accepts all supported image and video extensions"
    assert_file_contains "$SESSION_PAGE" "root.predefinedIds.filter(id => !present.includes(id))" \
        "SessionPage only offers predefined entries not yet in the menu"
    assert_file_contains "$ENTRY_LIST" "ListEditor {" \
        "SessionEntryList reuses the shared ListEditor component"
    assert_file_contains "$ADD_BTN" "DialogRowButton" \
        "AddSessionEntryButton uses Nexus DialogRowButton"
    assert_file_contains "$ADD_BTN" 'accessibleName: qsTr("Media label")' \
        "AddSessionEntryButton allows setting a custom label for media entries"
    assert_file_contains "$ENTRY_LIST" 'accessibleName: qsTr("Media label")' \
        "SessionEntryList allows editing a custom label for media entries"
}

test_default_labels_follow_the_language() {
    local labels="$REPO_ROOT/shell/modules/session/sessionLabels.js"
    assert_file_contains "$SESSION_CONTENT" "SessionLabels.resolve(entry, root.defaultLabels)" \
        "session drawer translates labels left at their English default"
    assert_file_contains "$ENTRY_LIST" "SessionLabels.resolve(entry, defaultLabels)" \
        "Nexus entry list translates labels left at their English default"
    assert_file_contains "$SESSION_PAGE" "label === root.defaultLabels[entry.id] ? \"\" : label" \
        "an unchanged predefined label is stored empty so it stays translated"

    if ! command -v node >/dev/null 2>&1; then
        return 0
    fi
    local out
    out=$(node -e '
const src = require("fs").readFileSync(process.argv[1], "utf8").replace(".pragma library", "");
const resolve = new Function(src + "; return resolve;")();
const fr = { shutdown: "Arrêt", reboot: "Redémarrer" };
console.log([
    resolve({ id: "shutdown", label: "Shut down" }, fr),
    resolve({ id: "reboot", label: "Reboot now" }, fr),
    resolve({ id: "reboot", label: "" }, fr),
    resolve({ id: "", label: "Custom" }, fr),
].join("|"));' "$labels")
    assert_eq "Arrêt|Reboot now|Redémarrer|Custom" "$out" \
        "English default labels are translated, labels chosen by the user are kept"
}

run_tests
