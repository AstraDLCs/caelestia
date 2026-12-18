#!/usr/bin/env bash
# Regression tests for drawer blur mask corners, inverted fillets, edge snapping, and context menu radius.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BLUR_DIR="$REPO_ROOT/shell/modules/drawers/blur"
CONTENT_WINDOW="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"

test_blur_corners_guard_zero_radius_corners() {
    local qml
    qml="$(cat "$BLUR_DIR/BlurCorners.qml")"

    assert_contains "$qml" "readonly property bool masked: GlobalConfig.appearance.blurMask" "corners only draw with blurMask on"
    assert_contains "$qml" "topLeftRadius: (masked && rTL >= 1) ? rTL : 0" "TL corner uses the native Region radius"
    assert_contains "$qml" "topRightRadius: (masked && rTR >= 1) ? rTR : 0" "TR corner uses the native Region radius"
    assert_contains "$qml" "bottomLeftRadius: (masked && rBL >= 1) ? rBL : 0" "BL corner uses the native Region radius"
    assert_contains "$qml" "bottomRightRadius: (masked && rBR >= 1) ? rBR : 0" "BR corner uses the native Region radius"
    assert_not_contains "$qml" "getXVal(" "corners must not emit per-strip Regions"
}

test_blur_offsets_snap_bounds_and_compute_inverted_radius() {
    local qml
    qml="$(cat "$BLUR_DIR/BlurOffsets.qml")"

    assert_contains "$qml" "property real invertedRadius: 0" "BlurOffsets must expose invertedRadius"
    assert_contains "$qml" "property real ir: (isActive && useMasks && !isIsland && root.invertedRadius > 0)" "ir must gate on active, masks, non-island, and invertedRadius > 0"
    assert_contains "$qml" "property real bX: (isActive && useMasks) ? Math.floor(rawBX) : 0" "bX must floor-snap to avoid 1px edge gaps"
    assert_contains "$qml" "property real bY: (isActive && useMasks) ? Math.floor(rawBY) : 0" "bY must floor-snap to avoid 1px edge gaps"
    assert_contains "$qml" "Math.ceil(rawBX + rawBW) - bX" "bW must ceil-snap right edge relative to bX"
    assert_contains "$qml" "Math.ceil(rawBY + rawBH) - bY" "bH must ceil-snap bottom edge relative to bY"
}

test_blur_inverted_corners_use_outer_arc_and_integer_snapping() {
    local qml
    qml="$(cat "$BLUR_DIR/BlurInvertedCorners.qml")"

    assert_contains "$qml" "wVal.push(1 - Math.sqrt(1 - Math.pow(1 - prev / steps, 2)))" "inverted corners must use prev / steps to reach the full fillet tip"
    assert_contains "$qml" "Math.floor(bX - ir * getWVal(1))" "left-side inverted strips must floor-snap x"
    assert_contains "$qml" "bX - Math.floor(bX - ir * getWVal(1))" "left-side inverted strips must meet bX flush"
    assert_contains "$qml" "Math.floor(bY + bH - ir * getYo(1))" "bottom-side inverted strips must floor-snap y"
    assert_contains "$qml" "bY + bH - Math.floor(bY + bH - ir * getYo(1))" "bottom-side inverted strips must meet bY + bH flush"
}

test_blur_mask_wires_inverted_corners() {
    local qml
    qml="$(cat "$BLUR_DIR/BlurMask.qml")"

    assert_contains "$qml" "property real invertedRadius: 0" "BlurMask must expose invertedRadius"
    assert_contains "$qml" "invertedRadius: root.invertedRadius" "BlurMask must forward invertedRadius to BlurOffsets"
    assert_contains "$qml" "BlurInvertedCorners {" "BlurMask must instantiate BlurInvertedCorners"
}

test_content_window_blob_drawers_and_context_menu_blur_masks() {
    local qml
    qml="$(cat "$CONTENT_WINDOW")"

    local inverted_count
    inverted_count="$(printf '%s\n' "$qml" | grep -c 'invertedRadius: bar.isIsland ? 0 : Config.border.smoothing')"
    assert_eq "9" "$inverted_count" "only the 9 blobGroup-attached drawers should set invertedRadius"

    local ctx_block
    ctx_block="$(awk '/target: desktopContextMenu\.visible \? desktopContextMenu\.backgroundItem : null/,/deformMatrix: contextMenuBg\.deformMatrix/' "$CONTENT_WINDOW")"
    assert_contains "$ctx_block" "radius: Surface.panelRounding" "desktopContextMenu BlurMask must match PanelBg rounding"
    assert_not_contains "$ctx_block" "invertedRadius" "floating desktopContextMenu BlurMask must not set invertedRadius"

    local sub_block
    sub_block="$(awk '/target: desktopContextMenu\.visible && \(desktopContextMenu\.submenuOpen/,/deformMatrix: contextSubmenuBg\.deformMatrix/' "$CONTENT_WINDOW")"
    assert_contains "$sub_block" "radius: Surface.panelRounding" "desktopContextMenu submenu BlurMask must match PanelBg rounding"
    assert_not_contains "$sub_block" "invertedRadius" "seamed submenu BlurMask must not set invertedRadius"
}

run_tests
