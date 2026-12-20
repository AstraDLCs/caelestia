#!/usr/bin/env bash
# Regression tests for drawer closing morph tuck, launcher OS-logo collapse, avatar gating, and blob fillet flare.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAUNCHER_WRAPPER="$REPO_ROOT/shell/modules/launcher/Wrapper.qml"
LAUNCHER_CONTENT="$REPO_ROOT/shell/modules/launcher/Content.qml"
PANELS="$REPO_ROOT/shell/modules/drawers/Panels.qml"
CONTENT_WINDOW="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"
BLOB_FRAG="$REPO_ROOT/shell/plugin/src/Caelestia/Blobs/shaders/blob.frag"

test_launcher_collapses_to_bottom_and_handles_os_logo() {
    local wrapper panels
    wrapper="$(cat "$LAUNCHER_WRAPPER")"
    panels="$(cat "$PANELS")"

    assert_contains "$wrapper" \
        'readonly property bool collapsesToBottom: !root.detached && hasEdgePanelBottom && (!anchoredToOsLogo || hasBarBottom)' \
        "OS-logo launcher must only collapse to bottom when the bar itself is at the bottom"
    assert_contains "$wrapper" \
        'clip: root.collapsesToBottom && (!root.avatarVisible || root.avatarOpenScale <= 0.01)' \
        "launcher clip must engage once the avatar has retracted so it clips into the bottom edge"
    assert_contains "$wrapper" \
        'height: root.collapsesToBottom ? implicitHeight * (1 - offsetScale) : implicitHeight' \
        "launcher height must shrink only when collapsing to the bottom edge"
    assert_contains "$panels" \
        'return launcher.collapsesToBottom ? (parent.height - height) : (parent.height - height * (1 - offsetScale));' \
        "Panels must use launcher.collapsesToBottom to avoid double-collapsing on top bar + bottom dock"
    assert_not_contains "$panels" \
        '5 * offsetScale' \
        "edge tuck must live in ContentWindow PanelBg instead of being duplicated in Panels.qml"
}

test_launcher_avatar_gates_layers_image_and_fallback() {
    local content layer_count
    content="$(cat "$LAUNCHER_CONTENT")"

    layer_count="$(printf '%s\n' "$content" | grep -c 'layer\.enabled: avatar\.visible && root\.visible')"
    assert_eq "2" "$layer_count" "both avatarClip and avatarMask must gate layer.enabled on avatar.visible && root.visible"
    assert_not_contains "$content" \
        'layer.enabled: avatarClip.visible && root.visible' \
        "avatar layers must not bind to local avatarClip.visible (stays true when parent is hidden)"
    assert_contains "$content" \
        'path: (avatar.visible && root.visible) ? (Style.avatarPath !== "" ? Style.avatarPath : `${Paths.home}/.face`) : ""' \
        "avatar CachingImage path must be cleared when hidden"
    assert_contains "$content" \
        'active: avatar.visible && root.visible && face.status !== Image.Ready' \
        "avatar fallback icon Loader must be gated on avatar.visible && root.visible"
}

test_panel_bg_applies_uniform_tuck_and_deform() {
    local window
    window="$(cat "$CONTENT_WINDOW")"

    local dash_block launcher_block popout_block
    dash_block="$(awk '/id: dashBg/,/}/' "$CONTENT_WINDOW")"
    launcher_block="$(awk '/id: launcherBg/,/}/' "$CONTENT_WINDOW")"
    popout_block="$(awk '/id: popoutBg/,/implicitHeight:/' "$CONTENT_WINDOW")"

    assert_contains "$dash_block" 'deformAmount: 0.1' \
        "dashBg keeps constant deformAmount 0.1"
    assert_contains "$dash_block" \
        'y: panel.y + panels.topMargin - (panels.dashboard.hasEdgePanelTop ? 5 * panels.dashboard.offsetScale : 0)' \
        "dashBg tucks 5px into a top edge panel while closing"

    assert_contains "$launcher_block" 'deformAmount: 0.1' \
        "launcherBg keeps constant deformAmount 0.1 to match dashBg"
    assert_not_contains "$launcher_block" 'offsetScale > 0 ?' \
        "launcherBg deformAmount must not zero out while open"
    assert_contains "$launcher_block" \
        'y: panel.y + panels.topMargin + (panels.launcher.vAnchor === "top" ? -5 : (panels.launcher.vAnchor === "bottom" ? 5 : 0)) * panels.launcher.offsetScale' \
        "launcherBg tucks 5px into top/bottom edge while closing"

    assert_contains "$popout_block" \
        'deformAmount: connectedToSidebar ? 0.03 : (panels.popouts.isDetached ? 0.05 : 0.1)' \
        "popoutBg uses consistent deformAmount 0.1 for standard popouts"
    assert_contains "$popout_block" \
        'readonly property real closeTuck: (panels.popouts.isDetached ? 0 : ((activePanel === dockPanel || activePanel.isIsland) ? Config.border.smoothing + 10 : Config.border.smoothing / 4)) * panels.popoutsWrapper.offsetScale' \
        "popoutBg scales tuck by host type (BlobRect vs BlobInvertedRect)"
    assert_contains "$popout_block" \
        'const tuck = popoutBg.closeTuck;' \
        "popoutBg reuses closeTuck on x and y"
    assert_contains "$popout_block" \
        'return baseX - panels.popoutsWrapper.width * shift - tuck;' \
        "left popoutBg tucks left into the edge panel"
    assert_contains "$popout_block" \
        'return baseX + tuck;' \
        "right popoutBg tucks right into the edge panel"
    assert_contains "$popout_block" \
        'return baseY - panels.popoutsWrapper.height * shift - tuck;' \
        "top popoutBg tucks up into the edge panel"
    assert_contains "$popout_block" \
        'return (connectedToSidebar ? baseY - Tokens.spacing.extraLarge - 10 : baseY) + tuck;' \
        "bottom popoutBg tucks down into the edge panel"
    assert_contains "$window" 'deformAmount: 0.1' \
        "ContentWindow defines the unified deformAmount"
}

test_blob_shader_preserves_full_fillet_flare() {
    local frag
    frag="$(cat "$BLOB_FRAG")"

    assert_contains "$frag" 'mergedSdf = smin(mergedSdf, dFrame, smoothFactor);' \
        "blob.frag must preserve full smoothFactor fillet blending against the frame"
    assert_not_contains "$frag" 'kArr' \
        "blob.frag must not clamp per-rect blend radius and flatten closing fillets"
}

run_tests
