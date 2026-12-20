#!/usr/bin/env bash
# suite: fast
# Verify QtMultimedia/CUDA is never imported eagerly at startup and video players load lazily.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_DIR="$REPO_ROOT/shell"

test_only_lazy_video_helpers_import_qtmultimedia() {
    local importers
    importers="$(grep -rn '^import QtMultimedia' "$SHELL_DIR" --include='*.qml' | cut -d: -f1 | sort -u)"
    local expected
    expected="$(printf '%s\n%s\n' \
        "$SHELL_DIR/components/images/CachingVideo.qml" \
        "$SHELL_DIR/components/images/LoopingVideo.qml" | sort -u)"

    assert_eq "$expected" "$importers" \
        "only CachingVideo.qml and LoopingVideo.qml may import QtMultimedia"
}

test_lazy_video_wrapper_loads_looping_video_without_qtmultimedia() {
    local lazy_src
    lazy_src="$(cat "$SHELL_DIR/components/images/LazyVideo.qml")"

    assert_not_contains "$lazy_src" 'import QtMultimedia' \
        "LazyVideo.qml must not import QtMultimedia directly"
    assert_contains "$lazy_src" 'Qt.resolvedUrl("LoopingVideo.qml")' \
        "LazyVideo.qml must load LoopingVideo.qml on demand via Loader.source"
    assert_contains "$lazy_src" 'active: root.active' \
        "LazyVideo.qml Loader must be gated on root.active"
}

test_audio_uses_pw_play_without_soundeffect() {
    local audio_src
    audio_src="$(cat "$SHELL_DIR/services/Audio.qml")"

    assert_not_contains "$audio_src" 'SoundEffect' \
        "Audio.qml must not use QtMultimedia SoundEffect"
    assert_contains "$audio_src" '"pw-play"' \
        "Audio.qml must play UI sounds via pw-play"
}

test_wallpaper_loads_caching_video_by_url() {
    local wall_src
    wall_src="$(cat "$SHELL_DIR/modules/background/Wallpaper.qml")"

    assert_not_contains "$wall_src" 'sourceComponent: CachingVideo' \
        "Wallpaper.qml must not reference CachingVideo statically"
    assert_contains "$wall_src" 'CachingVideo.qml' \
        "Wallpaper.qml must load CachingVideo.qml by URL in Loader.source"
}

run_tests
