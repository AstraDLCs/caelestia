#!/usr/bin/env bash
# suite: fast
# Verify fullscreen/background offscreen layers and startup overlays remain lazy-loaded.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_DIR="$REPO_ROOT/shell"

test_edit_mode_overlay_is_lazy_loaded_and_lockfrost_removed() {
    local shell_src
    shell_src="$(cat "$SHELL_DIR/shell.qml")"

    assert_not_contains "$shell_src" 'EditModeOverlay {}' \
        "EditModeOverlay must not be instantiated eagerly at startup"
    assert_contains "$shell_src" 'modules/background/EditModeOverlay.qml' \
        "EditModeOverlay must be loaded via Loader.source when edit mode is active"
    assert_contains "$shell_src" 'Qt.callLater(() => CUtils.trimComponentCache())' \
        "shell.qml must trim QML component cache when EditModeOverlay unloads"
    assert_contains "$(cat "$SHELL_DIR/modules/nexus/WindowFactory.qml")" 'Qt.callLater(() => CUtils.trimComponentCache())' \
        "WindowFactory must trim QML component cache when Nexus closes"
    assert_file_missing "$SHELL_DIR/modules/LockFrost.qml"
    assert_not_contains "$shell_src" 'LockFrost' \
        "shell.qml must not reference removed LockFrost"
}

test_content_window_gates_shadow_layer() {
    local cw_src
    cw_src="$(cat "$SHELL_DIR/modules/drawers/ContentWindow.qml")"

    assert_contains "$cw_src" 'layer.enabled: root.shadowOpacity > 0.01' \
        "ContentWindow layoutContainer layer must disable when shadowOpacity is zero"
}

test_only_background_instantiates_desktop_wallpaper() {
    local callers expected cw_src
    callers="$(grep -rnE '\bWallpaper\s*\{' "$SHELL_DIR" --include='*.qml' | cut -d: -f1 | sort -u)"
    expected="$SHELL_DIR/modules/background/Background.qml"

    assert_eq "$expected" "$callers" \
        "only Background.qml may instantiate the full desktop Wallpaper component"

    cw_src="$(cat "$SHELL_DIR/modules/drawers/ContentWindow.qml")"
    assert_contains "$cw_src" 'id: wallpaperLoader' \
        "ContentWindow overview must keep wallpaperLoader"
    local loader
    loader="$(sed -n '/id: wallpaperLoader/,/^        }/p' "$SHELL_DIR/modules/drawers/ContentWindow.qml")"
    assert_contains "$loader" 'active: visibilities.overview || overviewWallpaperLayer.opacity > 0' \
        "Overview should keep its resources only through the fade"
    assert_contains "$loader" 'id: overviewBlurMask' "the loader must own the mask"
    assert_contains "$loader" 'source: overviewWallpaperSource' "the loader must own the blur"
    assert_not_contains "$cw_src" 'Wallpaper {' \
        "ContentWindow overview must use a lightweight Image instead of Wallpaper"
}

test_keepalive_and_bar_layers_gate_on_visible() {
    local f
    for f in \
        "$SHELL_DIR/modules/launcher/Content.qml" \
        "$SHELL_DIR/modules/dashboard/dash/User.qml" \
        "$SHELL_DIR/modules/dashboard/media/LyricList.qml" \
        "$SHELL_DIR/modules/bar/components/workspaces/SpecialWorkspaces.qml" \
        "$SHELL_DIR/modules/sidebar/DinoGame.qml"; do
        assert_not_contains "$(cat "$f")" 'layer.enabled: true' \
            "$(basename "$f") must gate layer.enabled on visibility"
    done
}

test_continuous_rotations_use_render_thread_animator() {
    local bar_media shapes
    bar_media="$(cat "$SHELL_DIR/modules/bar/components/Media.qml")"
    shapes="$(cat "$SHELL_DIR/modules/background/DesktopShapes.qml")"

    assert_contains "$bar_media" 'RotationAnimator on rotation' \
        "bar Media vinyl spin must use render-thread RotationAnimator"
    assert_not_contains "$bar_media" 'NumberAnimation on rotation' \
        "bar Media vinyl spin must not use GUI-thread NumberAnimation"
    assert_contains "$shapes" 'RotationAnimator on rotation' \
        "DesktopShapes particle spin must use render-thread RotationAnimator"
    assert_not_contains "$shapes" 'NumberAnimation on rotation' \
        "DesktopShapes particle spin must not use GUI-thread NumberAnimation"
}

test_overview_blur_max_is_configurable_and_layer_gated() {
    local cw_src panel_src cfg_src
    cw_src="$(cat "$SHELL_DIR/modules/drawers/ContentWindow.qml")"
    panel_src="$(cat "$SHELL_DIR/modules/nexus/pages/panels/OverviewPanel.qml")"
    cfg_src="$(cat "$SHELL_DIR/plugin/src/Caelestia/Config/overviewconfig.hpp")"

    assert_contains "$cfg_src" 'CONFIG_PROPERTY(int, blurMax, 32)' \
        "OverviewConfig must define blurMax with default 32"
    assert_contains "$cw_src" 'blurMax: GlobalConfig.overview.blurMax' \
        "ContentWindow overview MultiEffect must bind blurMax to GlobalConfig.overview.blurMax"
    assert_contains "$cw_src" 'layer.enabled: visible && GlobalConfig.overview.disableWallpaperBlur' \
        "overviewWallpaperLayer must skip redundant group layer when full blur is active"
    assert_contains "$panel_src" 'setting: "blurMax"' \
        "OverviewPanel must expose a StepperRow for blurMax"
}

test_large_uniform_lists_enable_reuse_items() {
    local f
    for f in \
        "$SHELL_DIR/modules/clipboard/Content.qml" \
        "$SHELL_DIR/modules/dashboard/media/LyricList.qml" \
        "$SHELL_DIR/modules/nexus/navpane/SearchResults.qml" \
        "$SHELL_DIR/modules/nexus/pages/AppsPage.qml" \
        "$SHELL_DIR/modules/nexus/common/AppPickerRow.qml"; do
        assert_contains "$(cat "$f")" 'reuseItems: true' \
            "$(basename "$f") must enable reuseItems: true for delegate pooling"
    done
}

test_background_effects_gate_layer_enabled() {
    local vis_src lyrics_src
    vis_src="$(cat "$SHELL_DIR/modules/background/Visualiser.qml")"
    lyrics_src="$(cat "$SHELL_DIR/modules/background/DesktopLyrics.qml")"

    assert_contains "$vis_src" 'layer.enabled: root.opacity > 0 && root.opacity < 1' \
        "Visualiser wrapper layer must only be enabled during fade transitions"
    assert_contains "$lyrics_src" 'layer.enabled: fadeContainer.opacity > 0' \
        "DesktopLyrics fade layers must only be enabled when visible"
}

run_tests
