#!/usr/bin/env bash
# suite: fast
# Verify media thumbnails, CoverArt layers, and AmbientGlow stay gated on visibility.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_DIR="$REPO_ROOT/shell"

test_bar_media_gates_layers_and_art_source() {
    local src
    src="$(cat "$SHELL_DIR/modules/bar/components/Media.qml")"

    assert_contains "$src" 'layer.enabled: coverClip.visible' \
        "bar Media coverClip/coverMask layers must be gated on coverClip.visible"
    assert_contains "$src" 'source: root.visible ? root.artUrl : ""' \
        "bar Media FadeImage must clear source when hidden"
}

test_popout_media_gates_ambient_layers_and_glow() {
    local src
    src="$(cat "$SHELL_DIR/modules/bar/popouts/Media.qml")"

    assert_contains "$src" 'layer.enabled: root.visible' \
        "popout Media ambientCard/ambientMask layers must be gated on root.visible"
    assert_contains "$src" 'active: root.visible && Config.dashboard.ambientColor && !Colours.light' \
        "popout Media AmbientGlow must be gated on root.visible"
}

test_dashboard_media_and_preview_gate_ambient_glow() {
    local dash_src preview_src
    dash_src="$(cat "$SHELL_DIR/modules/dashboard/Media.qml")"
    preview_src="$(cat "$SHELL_DIR/modules/windowinfo/Preview.qml")"

    assert_contains "$dash_src" 'active: root.visible && Config.dashboard.ambientColor && !Colours.light' \
        "dashboard Media AmbientGlow must be gated on root.visible"
    assert_contains "$preview_src" 'active: root.visible && Config.overview.ambientColor && !Colours.light' \
        "windowinfo Preview AmbientGlow must be gated on root.visible"
}

test_cover_art_gates_layers_and_source_on_visible() {
    local src
    src="$(cat "$SHELL_DIR/components/widgets/CoverArt.qml")"

    assert_not_contains "$src" 'layer.enabled: true' \
        "CoverArt must not enable layers unconditionally while hidden"
    assert_eq "3" "$(grep -c 'layer.enabled: root.visible' "$SHELL_DIR/components/widgets/CoverArt.qml")" \
        "all 3 CoverArt layers must be gated on root.visible"
    assert_contains "$src" 'source: root.visible ? Players.getArtUrl(Players.active) : ""' \
        "CoverArt FadeImage must clear source when hidden"
}

run_tests
