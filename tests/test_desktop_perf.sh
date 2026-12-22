#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESKTOP="$REPO_ROOT/shell/modules/background"
BG_SRC="$(cat "$DESKTOP/Background.qml")"
BG_CONFIG="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/backgroundconfig.hpp")"
ICONS_SRC="$(cat "$DESKTOP/DesktopIcons.qml")"
BIG_SRC="$(cat "$DESKTOP/desktopicons/BigItem.qml")"
SYSTEM_SRC="$(cat "$DESKTOP/desktopicons/widgets/SystemWidget.qml")"
SHADER_SRC="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Components/shaders/liquidglass.frag")"
COMPONENTS_CMAKE="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Components/CMakeLists.txt")"

test_the_system_widget_only_builds_the_layout_it_shows() {
    assert_contains "$SYSTEM_SRC" 'active: root.tier === 0' "the ring layout must be a Loader tied to its tier"
    assert_contains "$SYSTEM_SRC" 'active: root.tier > 0' "the meter layout must be a Loader tied to its tier"
}

test_the_system_widget_has_no_endless_animation() {
    assert_not_contains "$SYSTEM_SRC" 'property: "slideProgress"' "the network graph must not slide on a loop"
    assert_contains "$SYSTEM_SRC" 'slideProgress: 1' "the network graph is drawn without a slide"
}

test_drag_previews_are_rebuilt_only_when_the_plan_changes() {
    assert_contains "$ICONS_SRC" 'property string previewPlanKey' "the last drop plan is remembered"
    assert_contains "$ICONS_SRC" 'if (planKey === previewPlanKey)' "an unchanged drop plan must not rebuild the preview"
    assert_contains "$ICONS_SRC" 'previewPlanKey = "";' "clearing the preview must forget the plan"
    assert_contains "$ICONS_SRC" 'if (span && span.w === w && span.h === h)' "an unchanged resize span must not rebuild the preview"
}

test_the_frosted_cards_share_one_blurred_wallpaper() {
    assert_contains "$ICONS_SRC" 'id: glassLoader' "the controller blurs the wallpaper once"
    assert_contains "$ICONS_SRC" 'readonly property Item glass: glassLoader.item' "the blurred wallpaper is exposed to the cards"
    assert_contains "$BIG_SRC" 'sourceItem: glassSource.Window.window ? root.controller.glass : null' "cards sample the shared blur"
    assert_not_contains "$BIG_SRC" 'blurEnabled: true' "cards must not blur the wallpaper themselves"
}

test_liquid_glass_shader_handles_radius_zero_and_transparent_source() {
    assert_contains "$COMPONENTS_CMAKE" 'shaders/liquidglass.frag' "liquidglass.frag must be compiled by CMake"
    assert_not_contains "$COMPONENTS_CMAKE" 'shaders/liquidglass.vert' "Qt built-in vertex shader must be used instead of custom liquidglass.vert"
    assert_contains "$SHADER_SRC" 'if (r <= 0.001 || q.x <= 0.0 || q.y <= 0.0)' \
        "sdSquircleBox must return exact Euclidean box SDF when radius is zero"
    assert_contains "$SHADER_SRC" 'if (srcAlpha > 0.001)' \
        "transparent wallpaper textures must not render opaque black"
    assert_contains "$SHADER_SRC" 'float shadowEnabled = pad > 0.0 ? smoothstep(0.0, 0.15, clamp(tintStrength, 0.0, 1.0)) : 0.0;' \
        "drop shadow must be guarded for zero pad and zero opacity"
    assert_contains "$SHADER_SRC" 'if (mask <= 0.001 && shadowEnabled <= 0.001)' \
        "shader must early-out outside card margin when shadow is disabled"
    assert_contains "$SHADER_SRC" 'if (mask < 0.999 && shadowEnabled > 0.001)' \
        "shadow SDF must not run inside opaque card pixels"
    assert_contains "$SHADER_SRC" 'if (baseTint < 0.999)' \
        "solid cards must skip refraction taps and tone mapping"

    if command -v python3 >/dev/null 2>&1; then
        python3 - <<'PY' || fail "sdSquircleBox radius=0 corner distance must match Euclidean box distance"
import math
def sd_squircle(px, py, bx, by, r):
    qx = abs(px) - bx + r
    qy = abs(py) - by + r
    circ = math.hypot(max(qx, 0.0), max(qy, 0.0))
    inside = min(max(qx, qy), 0.0)
    if r <= 0.001 or qx <= 0.0 or qy <= 0.0:
        return circ + inside - r
    qcx = max(qx / r, 1e-5)
    qcy = max(qy / r, 1e-5)
    super_d = (qcx ** 3.2 + qcy ** 3.2) ** (1.0 / 3.2) * r
    return (circ * 0.35 + super_d * 0.65) + inside - r

# At r=0 outside a 50x50 box, corner (60,60) and edge (64.1421356,0) must have identical distance.
dc = sd_squircle(60.0, 60.0, 50.0, 50.0, 0.0)
de = sd_squircle(50.0 + math.hypot(10.0, 10.0), 0.0, 50.0, 50.0, 0.0)
assert abs(dc - de) < 1e-6, f"r=0 corner mismatch: {dc} vs {de}"
assert sd_squircle(60.0, 60.0, 50.0, 50.0, 16.0) > 0.0
PY
    fi
}

test_liquid_glass_cards_avoid_double_fbo_and_double_border() {
    assert_contains "$BIG_SRC" 'sourceComponent: ShaderEffect {' "ShaderEffect must own glassSource directly to avoid an extra layer FBO"
    assert_not_contains "$BIG_SRC" 'layer.enabled: true' "BigItem must not wrap ShaderEffectSource in a second layer FBO"
    assert_contains "$BIG_SRC" 'active: root.visible && !root.hiddenByContent && !root.frameless && !!root.controller.glass' \
        "hidden or hiddenByContent cards must unload their glass FBO"
    assert_contains "$BIG_SRC" 'anchors.margins: -root.glassPad' \
        "glass loader must expand by glassPad for shadow and un-clamped edge refraction"
    assert_contains "$BIG_SRC" 'property real tintStrength: root.backgroundOpacity' \
        "shader tintStrength must follow the per-widget backgroundOpacity slider directly"
    assert_contains "$BIG_SRC" 'live: root.controller.quickshellWallpaperActive' \
        "static fallback glassSource must not continuously re-copy unchanged textures"
    assert_contains "$BIG_SRC" 'glassSource?.scheduleUpdate()' \
        "static fallback glassSource must refresh on sourceItem or sourceRect changes"
    assert_contains "$BIG_SRC" 'readonly property int glassRev: root.controller.glassRevision' \
        "static fallback glassSource must refresh when glassRevision advances"
    assert_contains "$BIG_SRC" 'id: glassRefreshTimer' \
        "static fallback glassSource must settle after MultiEffect renders its frame"
    assert_contains "$BIG_SRC" '((root.frameless || !!root.controller.glass) ? 0 : 1)' \
        "DesktopOverlay outline must be hidden while liquid glass renders its own specular rim"
    assert_contains "$BIG_SRC" 'color: (root.frameless || !!root.controller.glass) ? "transparent"' \
        "card fill must be transparent while liquid glass is active"
}

test_liquid_glass_fallback_is_lazy_static_and_quarter_res() {
    assert_contains "$ICONS_SRC" 'readonly property bool needsGlass: root.visible && !GameMode.enabled && root.widgetsActive && bigModel.count > 0 && root.cardTiles.some(t => t && t.visible && !t.frameless && !t.hiddenByContent)' \
        "needsGlass must gate on DesktopIcons.visible and active non-frameless widgets"
    assert_contains "$ICONS_SRC" 'Images.isVideo(path) || Images.isAnimated(path)' \
        "fallback glass image loader must skip video and animated wallpapers"
    assert_contains "$ICONS_SRC" 'Wallpapers.forScreen(root.screenData.name) || Wallpapers.current' \
        "fallback glass path must fall back to Wallpapers.current when per-screen mode is off"
    assert_contains "$ICONS_SRC" 'return m >= 0 ? m : Image.PreserveAspectCrop;' \
        "fallback fillMode must handle -1 from Wallpapers.fillModeFor"
    assert_contains "$ICONS_SRC" 'asynchronous: true' "fallback glass image must decode asynchronously"
    assert_contains "$ICONS_SRC" 'cache: false' "fallback glass image must not bloat the pixmap cache"
    assert_contains "$ICONS_SRC" 'sourceSize: Qt.size(Math.max(1, Math.ceil(root.width / 4)), Math.max(1, Math.ceil(root.height / 4)))' \
        "fallback glass image must load at quarter resolution"
    assert_contains "$ICONS_SRC" 'textureSize: Qt.size(Math.max(1, Math.ceil(root.width / 4)), Math.max(1, Math.ceil(root.height / 4)))' \
        "shared blur texture must render at quarter resolution"
    assert_contains "$ICONS_SRC" 'fallbackGlassImageLoader.item?.status === Image.Ready' \
        "glassLoader must wait until the fallback image is Ready before blurring"
    assert_contains "$ICONS_SRC" 'path.split("/").map(encodeURIComponent).join("/")' \
        "fallback glass URL must percent-encode special path characters"
    assert_contains "$ICONS_SRC" 'property int glassRevision: 0' \
        "DesktopIcons must expose glassRevision for static fallback refreshes"
}

test_the_desktop_layer_stays_above_plasmas_desktop_window() {
    assert_contains "$BG_SRC" 'WlrLayershell.layer: win.useBottomLayer ? WlrLayer.Bottom : WlrLayer.Background' \
        "the desktop uses Bottom on KWin and keeps the existing layer elsewhere"
    assert_contains "$BG_SRC" 'XDG_CURRENT_DESKTOP' \
        "the layer choice is scoped to the compositor that needs it"
}

test_hidden_desktop_widgets_can_be_paused() {
    assert_contains "$BG_CONFIG" 'CONFIG_PROPERTY(bool, onlyRunWidgetsWhenVisible, false)' \
        "the performance toggle must default to keeping widgets running"
    assert_contains "$BG_SRC" 'readonly property bool widgetsActive: DesktopVisibility.widgetsActive(modelData.name)' \
        "presets can pause widgets when the desktop is covered, while overlays keep them alive"
    assert_contains "$BG_SRC" 'widgetsActive: win.widgetsActive' \
        "desktop icons and their widgets receive the activity gate"
    assert_contains "$BG_SRC" '!ContextMenuStore.editMode && win.widgetsActive && Config.background.visualiser.enabled' \
        "the visualizer pauses while hidden"
    assert_contains "$BG_SRC" '!ContextMenuStore.editMode && win.widgetsActive && Config.background.musicSnowfall.enabled' \
        "music snowfall pauses while hidden"
    assert_contains "$BG_SRC" 'active: win.widgetsActive && !reloading' \
        "plugin background widgets pause while hidden"
    assert_contains "$ICONS_SRC" 'required property bool widgetsActive' \
        "desktop widgets receive their activity gate explicitly"
    assert_contains "$ICONS_SRC" 'active: !!root.glassSourceItem && root.needsGlass && !GameMode.enabled && root.widgetsActive && bigModel.count > 0' \
        "the shared card blur pauses while hidden or unused"
    assert_contains "$BIG_SRC" 'active: root.controller.widgetsActive' \
        "each desktop widget unloads while hidden and comes back when the desktop is visible"
}

test_music_snowfall_uses_snow_shader_and_honors_visibility_setting() {
    local music_src shader_src
    music_src="$(cat "$DESKTOP/MusicSnowfall.qml")"
    shader_src="$(cat "$REPO_ROOT/shell/components/effects/SnowShader.qml")"

    assert_not_contains "$music_src" 'windowHidesDesktopWidgets' \
        "MusicSnowfall must rely on Background.widgetsActive instead of bypassing onlyRunWidgetsWhenVisible"
    assert_not_contains "$music_src" 'visible: snowShader.visible' \
        "MusicSnowfall must stay visible at startup so SnowShader can activate when Players.active settles"
    assert_contains "$music_src" 'SnowShader {' \
        "MusicSnowfall must render through the shared SnowShader component"
    assert_contains "$shader_src" 'visible: root.opacity > 0' \
        "SnowShader must hide itself once faded out"
    assert_contains "$shader_src" 'active: (root.active || root.opacity > 0) && root.width > 0 && root.height > 0' \
        "SnowShader must unload its shader host after fading out"
    assert_contains "$shader_src" 'running: (root.active || root.opacity > 0) && Tokens.anim.enabled' \
        "SnowShader must stop its infinite animation when animations are disabled"
    assert_contains "$BG_SRC" 'z: 9' \
        "Background must layer MusicSnowfall above desktop icons (z: 9)"
}

test_desktop_widget_activity_follows_the_setting_and_overlays() {
    local visibility="$REPO_ROOT/shell/services/DesktopVisibility.qml"
    assert_file_exists "$visibility"
    check_qml_function "editing overlays keep the desktop interactive" "$visibility" interactive '
function setup({ edit = false, widgetEdit = false, overview = false, rename = false } = {}) {
    globalThis.ContextMenuStore = { editMode: edit };
    globalThis.WidgetEditor = { active: widgetEdit };
    globalThis.Kwin = {
        screenForName: name => ({ name }),
        monitorFor: screen => "monitor:" + screen.name,
    };
    globalThis.Visibilities = { screens: new Map([["monitor:eDP-1", { overview }]]) };
    globalThis.DesktopLayout = { controllerFor: () => ({ renameActive: rename }) };
}
setup();
assert.strictEqual(interactive("eDP-1"), false, "an idle desktop is not interactive");
setup({ edit: true });
assert.strictEqual(interactive("eDP-1"), true, "context-menu edit mode is interactive");
setup({ widgetEdit: true });
assert.strictEqual(interactive("eDP-1"), true, "the widget editor is interactive");
setup({ overview: true });
assert.strictEqual(interactive("eDP-1"), true, "overview is interactive");
setup({ rename: true });
assert.strictEqual(interactive("eDP-1"), true, "renaming is interactive");'
    check_qml_function "widget activity follows the setting, coverage, and overlay state" "$visibility" widgetsActive '
function setup({ enabled = true, covered = true, overlay = false } = {}) {
    globalThis.GlobalConfig = { forScreen: () => ({ background: { onlyRunWidgetsWhenVisible: enabled } }) };
    globalThis.Kwin = {
        windowHidesDesktopWidgets: () => covered,
    };
    globalThis.root = { interactive: () => overlay };
}
setup({ enabled: false });
assert.strictEqual(widgetsActive("eDP-1"), true, "disabled setting keeps the old always-running behaviour");
setup();
assert.strictEqual(widgetsActive("eDP-1"), false, "covered desktop pauses widgets when enabled");
setup({ overlay: true });
assert.strictEqual(widgetsActive("eDP-1"), true, "an interactive overlay keeps widgets loaded");
setup({ covered: false });
assert.strictEqual(widgetsActive("eDP-1"), true, "an uncovered desktop keeps widgets running");'
}

run_tests
