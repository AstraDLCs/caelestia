#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_QML="$REPO_ROOT/shell/shell.qml"
GATE="$REPO_ROOT/shell/modules/whatsnew/WhatsNewGate.qml"
WINDOW="$REPO_ROOT/shell/modules/whatsnew/WhatsNewWindow.qml"

test_the_window_stays_hidden_until_the_state_file_is_read() {
    local window
    window="$(cat "$WINDOW")"

    assert_contains "$window" 'visible: root.loaded && root.shown' \
        "a window is visible unless told otherwise, so what it shows must be bound, not assigned once the file has been read"
    assert_not_contains "$window" 'root.visible =' \
        "assigning visible after the state file loads leaves the window mapped for as long as the read takes"
}

test_window_is_content_first() {
    local window
    window="$(cat "$WINDOW")"

    assert_not_contains "$window" 'startupTimer' \
        "the What's New window must not hold content behind a startup timer"
    assert_not_contains "$window" 'holdTimer' \
        "the What's New window must not hold content behind a hold timer"
    assert_not_contains "$window" 'interval: 2300' \
        "the What's New window must not keep the old multi-second intro delay"
    assert_not_contains "$window" 'qsTr("Skip")' \
        "content-first opening does not need a skip-intro control"
    assert_contains "$window" 'Tokens.anim.enabled' \
        "entrance and transition motion must respect the shell's animation setting"
    assert_contains "$window" 'qsTr("Close")' \
        "pointer users need a visible close control in the header"
    assert_contains "$window" 'qsTr("Mark all as read")' \
        "the briefing must let users clear unread marks without closing"
    assert_contains "$window" 'qsTr("Got it")' \
        "the primary dismissal stays in the footer"
}

test_window_uses_module_components() {
    local name
    for name in ReleaseHero EntryCard EntryMedia CategoryPill CategoryChip; do
        assert_file_exists "$REPO_ROOT/shell/modules/whatsnew/$name.qml"
    done

    local window card
    window="$(cat "$WINDOW")"
    card="$(cat "$REPO_ROOT/shell/modules/whatsnew/EntryCard.qml")"

    assert_contains "$window" 'ReleaseHero {' "the latest release must lead with the release hero"
    assert_contains "$window" 'EntryCard {' "category sections must render entry cards"
    assert_contains "$window" 'CategoryChip {' "the briefing needs category filter chips"
    assert_contains "$card" 'EntryMedia {' "entry previews belong to the shared media component"
    assert_not_contains "$window" 'LazyVideo' "video loading must stay inside EntryMedia"
    assert_contains "$card" 'Accessible.role: Accessible.ListItem' "entry cards must expose their role to assistive tech"
    assert_contains "$(cat "$REPO_ROOT/shell/modules/whatsnew/CategoryChip.qml")" 'Accessible.checked: root.selected' \
        "filter chips must expose their selected state"
}

test_shell_uses_lazy_whatsnew_gate() {
    local shell_src gate_src
    shell_src="$(cat "$SHELL_QML")"
    gate_src="$(cat "$GATE")"

    assert_contains "$shell_src" 'WhatsNew.WhatsNewGate {}' \
        "shell.qml must mount WhatsNewGate instead of eager WhatsNewWindow"
    assert_not_contains "$shell_src" 'WhatsNew.WhatsNewWindow {}' \
        "WhatsNewWindow must not be instantiated eagerly at startup"
    assert_contains "$gate_src" 'Qt.resolvedUrl("WhatsNewWindow.qml")' \
        "WhatsNewGate must lazy-load WhatsNewWindow.qml via Loader.source"
    assert_contains "$gate_src" 'root.windowActive = false' \
        "WhatsNewGate must unload WhatsNewWindow when dismissed"
    assert_contains "$gate_src" 'Qt.callLater(() => CUtils.trimComponentCache())' \
        "WhatsNewGate must trim QML component cache via a JS closure after unloading"
    assert_not_contains "$gate_src" 'Qt.callLater(CUtils.trimComponentCache)' \
        "WhatsNewGate must not pass a bare C++ Q_INVOKABLE reference to Qt.callLater"
    assert_contains "$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/cutils.hpp")" 'void trimComponentCache() const;' \
        "CUtils must expose trimComponentCache()"
    assert_contains "$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/cutils.cpp")" 'engine->trimComponentCache();' \
        "CUtils::trimComponentCache must call QQmlEngine::trimComponentCache()"
}

run_tests
