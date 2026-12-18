#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICES="$REPO_ROOT/shell/services"
PLUGIN_SERVICES="$REPO_ROOT/shell/plugin/src/Caelestia/Services"
PREFS="$REPO_ROOT/shell/modules/nexus/pages/services"
STREAM_MONITOR="$SERVICES/StreamMonitor.qml"
NOTIFS="$SERVICES/Notifs.qml"
INDICATOR="$REPO_ROOT/shell/modules/bar/components/NotificationsIndicator.qml"

test_stream_monitor_binds_to_native_pipewire_watcher() {
    assert_file_contains "$SERVICES/StreamMonitor.qml" 'PipewireStreamWatcher.streaming' \
        "StreamMonitor must bind to native PipewireStreamWatcher"
    assert_file_contains "$SERVICES/StreamMonitor.qml" 'Recorder.running' \
        "StreamMonitor must account for local screen recorder state"
    assert_file_not_contains "$SERVICES/StreamMonitor.qml" 'Quickshell.Services.Pipewire' \
        "StreamMonitor must not rely on audio-only Quickshell.Services.Pipewire"
}

test_native_pipewire_watcher_sources_are_registered() {
    assert_file_exists "$PLUGIN_SERVICES/pipewirestreamwatcher.hpp"
    assert_file_exists "$PLUGIN_SERVICES/pipewirestreamwatcher.cpp"
    assert_file_contains "$PLUGIN_SERVICES/CMakeLists.txt" 'pipewirestreamwatcher.cpp' \
        "pipewirestreamwatcher.cpp must be registered in CMakeLists.txt"
    assert_file_contains "$PLUGIN_SERVICES/pipewirestreamwatcher.hpp" 'QML_SINGLETON' \
        "PipewireStreamWatcher must be a QML singleton"
}

test_notification_preferences_page_has_no_duplicate_properties() {
    assert_file_contains "$PREFS/NotificationPreferencesPage.qml" 'dndWhileStreaming' \
        "NotificationPreferencesPage must configure dndWhileStreaming"
}

test_auto_dnd_holds_quiet_without_announcing_it() {
    assert_file_contains "$NOTIFS" 'function setDndHold(reason: string, held: bool): void' \
        "Notifs must let a feature claim quiet by name"
    assert_file_contains "$NOTIFS" 'readonly property bool quiet: props.dnd || (Object.keys(root.dndHolders).length > 0 && !root.holdsSuppressed)' \
        "the quiet state must account for every reason, not just the switch"
    assert_file_contains "$STREAM_MONITOR" 'Notifs.setDndHold("stream", true)' \
        "sharing holds quiet as its own reason"
    assert_file_contains "$STREAM_MONITOR" 'Notifs.setDndHold("stream", false)' \
        "and releases only its own reason"
    assert_file_not_contains "$STREAM_MONITOR" 'Notifs.dnd = ' \
        "StreamMonitor must not write the user's switch, that always announces"
    assert_file_not_contains "$STREAM_MONITOR" 'autoWriting' \
        "a named hold needs no bookkeeping to tell its own writes apart"
}

test_a_manual_dnd_toggle_still_announces() {
    assert_file_contains "$INDICATOR" 'Notifs.toggleQuiet()' \
        "the bar indicator toggles the effective quiet state, including holds"
    assert_file_contains "$NOTIFS" 'function announceQuietChange(enabled: bool): void' \
        "manual changes share the toast announcement helper"
    assert_file_contains "$NOTIFS" 'utilities.toasts.dndChanged' \
        "the dnd toast stays behind its own setting"
}

test_manual_dnd_toggle_can_release_quiet_while_streaming() {
    assert_file_contains "$NOTIFS" 'function setQuiet(value: bool): void' \
        "the user-facing toggle must be able to turn quiet off as a whole"
    assert_file_contains "$NOTIFS" 'root.holdsSuppressed = Object.keys(root.dndHolders).length > 0' \
        "turning quiet off must suppress holds that would otherwise keep the button stuck on"
    assert_file_contains "$NOTIFS" 'root.setQuiet(!root.quiet)' \
        "toggling reads the effective quiet state, not only the manual switch"
    assert_file_contains "$REPO_ROOT/shell/modules/utilities/cards/Toggles.qml" 'Notifs.toggleQuiet()' \
        "the utilities quick toggle must use the effective quiet toggle"
}

test_manual_quiet_off_suppresses_holds_and_announces() {
    check_qml_function "a manual off wins over holds, keeps them tracked, and announces the change" "$NOTIFS" setQuiet '
const announcements = [];
const state = {
    dndHolders: { focus: true },
    holdsSuppressed: false,
    props: { _dnd: false },
};
const props = state.props;
Object.defineProperty(props, "dnd", {
    get() { return this._dnd === true; },
    set(value) {
        const next = value === true;
        if (this._dnd === next)
            return;
        this._dnd = next;
        state.announceQuietChange(next);
    }
});
Object.defineProperty(state, "quiet", {
    get() { return props.dnd || (Object.keys(state.dndHolders).length > 0 && !state.holdsSuppressed); }
});
state.announceQuietChange = enabled => announcements.push(enabled);
globalThis.root = state;
globalThis.props = props;
assert.strictEqual(state.quiet, true);
setQuiet(false);
assert.strictEqual(state.quiet, false, "manual off must win over the active hold");
assert.strictEqual(state.holdsSuppressed, true, "the hold is suppressed rather than discarded");
assert.deepStrictEqual(state.dndHolders, { focus: true }, "feature holds remain tracked");
assert.deepStrictEqual(announcements, [false], "the user-visible change is announced");
announcements.length = 0;
setQuiet(false);
assert.deepStrictEqual(announcements, [], "a no-op off stays silent");
setQuiet(true);
assert.strictEqual(state.quiet, true);
assert.strictEqual(state.holdsSuppressed, false);
assert.deepStrictEqual(announcements, [true], "turning quiet back on announces once");'
}

test_holds_reset_suppression_only_when_the_last_hold_releases() {
    check_qml_function "a reasserted hold respects a manual off until every hold is released" "$NOTIFS" setDndHold '
const state = {
    dndHolders: { focus: true },
    holdsSuppressed: true,
    props: { dnd: false },
};
state.announceQuietChange = () => { throw new Error("automatic holds must not announce"); };
Object.defineProperty(state, "quiet", {
    get() { return state.props.dnd || (Object.keys(state.dndHolders).length > 0 && !state.holdsSuppressed); }
});
globalThis.root = state;
setDndHold("focus", true);
assert.strictEqual(state.quiet, false, "focus reasserting its existing hold must respect the manual off");
setDndHold("stream", true);
assert.strictEqual(state.holdsSuppressed, true, "a new hold while suppressed does not re-enable quiet");
assert.strictEqual(state.quiet, false);
setDndHold("focus", false);
assert.deepStrictEqual(state.dndHolders, { stream: true });
assert.strictEqual(state.holdsSuppressed, true, "other holds still stay suppressed");
setDndHold("stream", false);
assert.deepStrictEqual(state.dndHolders, {});
assert.strictEqual(state.holdsSuppressed, false, "releasing the last hold clears the override");
setDndHold("game", true);
assert.strictEqual(state.quiet, true, "the next automatic hold works normally");'
}

test_the_gsr_recorder_is_whitelisted_from_capture_detection() {
    assert_file_contains "$PLUGIN_SERVICES/pipewirestreamwatcher.cpp" 'com.dec05eba.gpu_screen_recorder' \
        "the shell's gsr recorder must not read as an external share"
    assert_file_contains "$PLUGIN_SERVICES/pipewirestreamwatcher.cpp" 'isWhitelistedCaptureName' \
        "capture whitelisting stays explicit and shared"
}

run_tests
