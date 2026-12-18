#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AUDIO="$REPO_ROOT/shell/services/Audio.qml"
VISUALISER="$REPO_ROOT/shell/modules/background/Visualiser.qml"
MEDIASHAPES="$REPO_ROOT/shell/modules/dashboard/dash/MediaShapes.qml"

test_volume_feedback_is_not_an_app_stream() {
    local qml
    qml="$(cat "$AUDIO")"

    assert_contains "$qml" 'name === "libcanberra"' \
        "Plasma's transient volume feedback should not enter the app-stream list"
    assert_contains "$qml" 'if (name === root.selfAppName || name === "libcanberra")' \
        "the shell's own sounds and Plasma feedback should both be filtered"
    assert_contains "$qml" 'root.getStreamName(stream) === "libcanberra"' \
        "output capture still notices transient system sounds"
}

test_the_visualiser_knows_which_capture_mode_it_is_in() {
    local audio vis
    audio="$(cat "$AUDIO")"
    vis="$(cat "$VISUALISER")"

    assert_contains "$audio" 'readonly property bool visualiserInputMode: GlobalConfig.services.visualiserInput === VisualiserInput.Input' \
        "the audio service distinguishes microphone capture from output capture"
    assert_contains "$audio" 'root.source?.ready === true && !root.sourceMuted' \
        "microphone mode only needs a ready, unmuted source"
    assert_contains "$vis" 'readonly property bool audioPresent: Audio.visualiserSourceActive || (!Audio.visualiserInputMode && (Players.active?.isPlaying ?? false))' \
        "input mode must not depend on an output stream or player"
    assert_contains "$vis" 'active: root.opacity > 0 && (root.audioPresent || (root.settling && Tokens.anim.enabled))' \
        "the bars stay mounted briefly to settle after audio stops"
    assert_contains "$vis" 'root.settling && Tokens.anim.enabled ? Array(Math.max(0, Audio.cava?.values?.length ?? 0)).fill(0) : []' \
        "the settle animation targets zeros"
    assert_contains "$vis" 'sourceComponent: ServiceRef {' \
        "cava is still released when there is no audio"
}

test_media_shapes_unload_cava_when_there_is_no_source() {
    local qml
    qml="$(cat "$MEDIASHAPES")"

    assert_contains "$qml" 'readonly property bool audioSourceActive: Audio.visualiserSourceActive || root.isPlaying' \
        "media shapes share the audio source predicate"
    assert_contains "$qml" 'active: root.visible && root.audioSourceActive' \
        "cava and the beat tracker only run while a source is active"
    assert_contains "$qml" 'onAudioSourceActiveChanged: {' \
        "stale audio state is cleared when the source goes away"
}

run_tests
