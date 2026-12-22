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
CACHING_IMAGE="$REPO_ROOT/shell/components/images/CachingImage.qml"
USER_AVATAR_HPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/useravatar.hpp"
USER_AVATAR_CPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/useravatar.cpp"
SHELL_STATE="$REPO_ROOT/shell/services/ShellState.qml"
DASH_USER="$REPO_ROOT/shell/modules/dashboard/dash/User.qml"
DASH_WRAPPER="$REPO_ROOT/shell/modules/dashboard/Wrapper.qml"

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
        'path: (avatar.visible && root.visible) ? (Style.avatarPath !== "" ? Style.avatarPath : UserAvatar.path) : ""' \
        "avatar CachingImage path must be cleared when hidden and guarded by UserAvatar.path"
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

test_avatar_face_revision_reloads_cleanly() {
    local caching_image avatar_hpp avatar_cpp shell_state dash_user dash_wrapper launcher_content
    caching_image="$(cat "$CACHING_IMAGE")"
    avatar_hpp="$(cat "$USER_AVATAR_HPP")"
    avatar_cpp="$(cat "$USER_AVATAR_CPP")"
    shell_state="$(cat "$SHELL_STATE")"
    dash_user="$(cat "$DASH_USER")"
    dash_wrapper="$(cat "$DASH_WRAPPER")"
    launcher_content="$(cat "$LAUNCHER_CONTENT")"

    assert_contains "$caching_image" 'if (!root._ready || root.path === "")' \
        "CachingImage must skip revision reload before completion or when path is empty"
    assert_contains "$caching_image" 'if (root)' \
        "CachingImage must guard root inside Qt.callLater"
    assert_contains "$caching_image" 'source: root._reloading ? "" : IUtils.urlForPath(path, fillMode)' \
        "CachingImage must toggle source through empty string to bypass image provider cache"

    assert_contains "$avatar_hpp" 'QML_SINGLETON' \
        "UserAvatar must be exposed as a QML singleton"
    assert_contains "$avatar_cpp" 'org.freedesktop.Accounts' \
        "UserAvatar must talk to AccountsService over system D-Bus"
    assert_contains "$avatar_cpp" 'SetIconFile' \
        "UserAvatar must update KDE AccountsService via SetIconFile"
    assert_contains "$avatar_cpp" 'QTemporaryFile' \
        "UserAvatar must stage ~/.face writes in a sibling temp file"
    assert_contains "$avatar_cpp" '::rename(' \
        "UserAvatar must replace ~/.face atomically with rename(2) instead of following symlinks"
    assert_contains "$avatar_cpp" 'isReadableFile' \
        "UserAvatar must guard missing or unreadable avatar files"
    assert_contains "$avatar_cpp" 'directoryChanged' \
        "UserAvatar must watch parent dir while ~/.face does not exist"

    assert_not_contains "$shell_state" 'faceWatch' \
        "ShellState must not carry QML FileView avatar watchers"
    assert_not_contains "$shell_state" 'setFace' \
        "ShellState must not spawn shell scripts for avatar updates"

    assert_contains "$dash_wrapper" 'root._pendingAvatarRequestId = UserAvatar.setAvatar(path)' \
        "dashboard picker must track its own UserAvatar requestId"
    assert_contains "$dash_user" 'cache: false' \
        "dashboard avatar must disable QQuickPixmapCache so source toggle refetches"
    assert_contains "$dash_user" 'path: UserAvatar.path' \
        "dashboard avatar must use guarded UserAvatar.path"
    assert_contains "$dash_user" 'revision: UserAvatar.revision' \
        "dashboard avatar must bind revision to UserAvatar.revision"
    assert_contains "$launcher_content" 'cache: false' \
        "launcher avatar must disable QQuickPixmapCache so source toggle refetches"
    assert_contains "$launcher_content" 'revision: Style.avatarPath !== "" ? 0 : UserAvatar.revision' \
        "launcher avatar must bind revision only when showing the system avatar"
}

run_tests
