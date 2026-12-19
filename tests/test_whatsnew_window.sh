#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_QML="$REPO_ROOT/shell/shell.qml"
WHATSNEW_DIR="$REPO_ROOT/shell/modules/whatsnew"
GATE="$WHATSNEW_DIR/WhatsNewGate.qml"
WINDOW="$WHATSNEW_DIR/WhatsNewWindow.qml"

test_the_window_stays_hidden_until_the_state_file_is_read() {
    local window
    window="$(cat "$WINDOW")"

    assert_contains "$window" 'visible: root.loaded && root.shown' \
        "a window is visible unless told otherwise, so what it shows must be bound, not assigned once the file has been read"
    assert_not_contains "$window" 'root.visible =' \
        "assigning visible after the state file loads leaves the window mapped for as long as the read takes"
}

test_window_is_content_first() {
    local all
    all="$(cat "$WHATSNEW_DIR"/*.qml)"

    assert_not_contains "$all" 'startupTimer' \
        "the What's New window must not hold content behind a startup timer"
    assert_not_contains "$all" 'holdTimer' \
        "the What's New window must not hold content behind a hold timer"
    assert_not_contains "$all" 'interval: 2300' \
        "the What's New window must not keep the old multi-second intro delay"
    assert_not_contains "$all" 'qsTr("Skip")' \
        "content-first opening does not need a skip-intro control"
    assert_contains "$all" 'Tokens.anim.enabled' \
        "entrance and transition motion must respect the shell's animation setting"
    assert_contains "$all" 'qsTr("Close")' \
        "pointer users need a visible close control in the header"
    assert_contains "$all" 'qsTr("Mark all as read")' \
        "the briefing must let users clear unread marks without closing"
    assert_contains "$all" 'qsTr("Got it")' \
        "the primary dismissal stays in the footer"
}

test_window_uses_module_components() {
    local name
    for name in WhatsNewModel WhatsNewHeader WhatsNewFilterBar WhatsNewFooter ReleaseGroup ReleaseHero ReleaseGlyph EntryCard EntryActions EntryPresentation EntryMedia WhatsNewIconAction CategoryPill CategoryChip; do
        assert_file_exists "$WHATSNEW_DIR/$name.qml"
    done

    local window all card hero
    window="$(cat "$WINDOW")"
    all="$(cat "$WHATSNEW_DIR"/*.qml)"
    card="$(cat "$WHATSNEW_DIR/EntryCard.qml")"
    hero="$(cat "$WHATSNEW_DIR/ReleaseHero.qml")"

    assert_contains "$window" 'WhatsNewModel {' "derived release models belong to the model component"
    assert_contains "$window" 'WhatsNewHeader {' "the window must compose the header component"
    assert_contains "$window" 'WhatsNewFilterBar {' "the window must compose the filter bar component"
    assert_contains "$window" 'WhatsNewFooter {' "the window must compose the footer component"
    assert_contains "$window" 'ReleaseGroup {' "the window must compose release groups"
    assert_not_contains "$window" 'function buildGroups' "grouping logic must stay out of the window shell"
    assert_contains "$all" 'ReleaseHero {' "the latest release must lead with the release hero"
    assert_contains "$all" 'EntryCard {' "category sections must render entry cards"
    assert_contains "$all" 'CategoryChip {' "the briefing needs category filter chips"
    assert_contains "$card" 'EntryMedia {' "entry previews belong to the shared media component"
    assert_contains "$card" 'EntryActions {' "entry cards must reuse the shared action row"
    assert_contains "$card" 'EntryPresentation {' "entry cards must reuse the shared presentation state"
    assert_contains "$card" 'WhatsNewIconAction {' "entry cards must reuse the shared icon action"
    assert_contains "$hero" 'EntryActions {' "the hero must reuse the shared action row"
    assert_contains "$hero" 'EntryPresentation {' "the hero must reuse the shared presentation state"
    assert_contains "$hero" 'ReleaseGlyph {' "hero glyph artwork belongs to its own component"
    assert_not_contains "$card" 'onRevealedChanged' "entry reveal logic must stay in EntryPresentation"
    assert_not_contains "$hero" 'onRevealedChanged' "hero reveal logic must stay in EntryPresentation"
    assert_not_contains "$card" 'IconTextButton {' "entry actions must not be duplicated in the card"
    assert_not_contains "$hero" 'IconTextButton {' "entry actions must not be duplicated in the hero"
    assert_not_contains "$window" 'component IconAction' "icon actions must stay in the shared component"
    assert_not_contains "$window" 'LazyVideo' "video loading must stay inside EntryMedia"
    assert_contains "$card" 'Accessible.role: Accessible.ListItem' "entry cards must expose their role to assistive tech"
    local chip
    chip="$(cat "$WHATSNEW_DIR/CategoryChip.qml")"
    assert_contains "$chip" 'Accessible.checked: root.selected' \
        "filter chips must expose their selected state"
    assert_contains "$chip" 'Accessible.onPressAction: root.activated()' \
        "filter chips must expose an accessible activation action"
    assert_contains "$chip" 'root.forceActiveFocus()' \
        "clicking a filter chip must move keyboard focus to it"
}

test_counts_use_plural_forms() {
    local all header group model
    all="$(cat "$WHATSNEW_DIR"/*.qml)"
    header="$(cat "$WHATSNEW_DIR/WhatsNewHeader.qml")"
    group="$(cat "$WHATSNEW_DIR/ReleaseGroup.qml")"
    model="$(cat "$WHATSNEW_DIR/WhatsNewModel.qml")"

    assert_contains "$model" 'root.latestCount === 1 ? qsTr("1 change") : qsTr("%1 changes").arg(root.latestCount)' \
        "the release subtitle must use the singular form for one change"
    assert_contains "$group" 'root.group.count === 1 ? qsTr("1 change") : qsTr("%1 changes").arg(root.group.count)' \
        "older release headings must use the singular form for one change"
    assert_contains "$header" 'root.unreadCount === 1 ? qsTr("1 unread update") : qsTr("%1 unread updates").arg(root.unreadCount)' \
        "the unread pill's accessible name must use the singular form for one update"
    assert_contains "$header" 'root.unreadCount === 1 ? qsTr("1 new update") : qsTr("%1 new updates").arg(root.unreadCount)' \
        "the unread pill label must use the singular form for one update"
    assert_not_contains "$all" 'change(s)' \
        "untranslated Qt plural strings render the (s) suffix literally; branch on count instead"
    assert_not_contains "$all" 'update(s)' \
        "untranslated Qt plural strings render the (s) suffix literally; branch on count instead"
}

test_unread_count_counts_unread_entries() {
    local model
    model="$(cat "$WHATSNEW_DIR/WhatsNewModel.qml")"

    assert_contains "$model" 'entries.filter(entry => root.isUnread(entry)).length' \
        "the unread count must count entries that are unread, not entries that are read"
    assert_not_contains "$model" '!root.isUnread(entry)' \
        "negating isUnread while counting unread entries inverts the header and dismissal state"
}

test_media_pause_keeps_video_loaded() {
    local media lazy looping
    media="$(cat "$WHATSNEW_DIR/EntryMedia.qml")"
    lazy="$(cat "$REPO_ROOT/shell/components/images/LazyVideo.qml")"
    looping="$(cat "$REPO_ROOT/shell/components/images/LoopingVideo.qml")"

    assert_contains "$media" 'paused: !root.playing' \
        "pausing a preview must pause playback instead of unloading the video and hiding its frame"
    assert_contains "$media" 'active: root.active && root.isVideo' \
        "video loading must stay tied to visibility rather than the play state"
    assert_contains "$media" 'playing: root.playing && Tokens.anim.enabled' \
        "animated stills must respect the media play state and reduced motion"
    assert_contains "$lazy" 'property bool paused' "LazyVideo must forward pause state to the loaded player"
    assert_contains "$looping" 'property bool paused' "LoopingVideo must support pausing while keeping the frame"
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
