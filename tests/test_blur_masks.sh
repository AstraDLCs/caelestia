#!/usr/bin/env bash
# Regression tests for drawer blur mask corners, inverted fillets, edge snapping, and context menu radius.

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BLUR_DIR="$REPO_ROOT/shell/modules/drawers/blur"
CONTENT_WINDOW="$REPO_ROOT/shell/modules/drawers/ContentWindow.qml"

test_blur_mask_is_one_native_rounded_region() {
    local qml
    qml="$(cat "$BLUR_DIR/BlurMask.qml")"

    assert_contains "$qml" "readonly property bool masked: GlobalConfig.appearance.blurMask" "the mask only draws with blurMask on"
    assert_contains "$qml" "topLeftRadius: (root.masked && root.active && root.rTL >= 1) ? root.rTL : 0" "TL corner uses the native Region radius"
    assert_contains "$qml" "topRightRadius: (root.masked && root.active && root.rTR >= 1) ? root.rTR : 0" "TR corner uses the native Region radius"
    assert_contains "$qml" "bottomLeftRadius: (root.masked && root.active && root.rBL >= 1) ? root.rBL : 0" "BL corner uses the native Region radius"
    assert_contains "$qml" "bottomRightRadius: (root.masked && root.active && root.rBR >= 1) ? root.rBR : 0" "BR corner uses the native Region radius"
    assert_contains "$qml" "BlurInvertedCorners {" "BlurMask still adds the concave fillets"
    assert_contains "$qml" "property real invertedRadius: 0" "BlurMask must expose invertedRadius"
    assert_not_contains "$qml" "BlurBodies {" "the cross helper is redundant with the rounded Region"
    assert_not_contains "$qml" "BlurCorners {" "corner strips are replaced by the root Region"
    assert_not_contains "$qml" "blurQuality" "blur quality no longer controls native rounded geometry"
    if [[ -e "$BLUR_DIR/BlurBodies.qml" || -e "$BLUR_DIR/BlurCorners.qml" ]]; then
        fail "obsolete strip mask helpers must be deleted"
    fi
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
    assert_not_contains "$qml" "blurQuality" "blur quality is no longer part of the native mask"
}

test_blur_inverted_corners_use_native_ellipse_fillets() {
    local qml fillet count
    qml="$(cat "$BLUR_DIR/BlurInvertedCorners.qml")"
    fillet="$(cat "$BLUR_DIR/BlurFillet.qml")"

    assert_contains "$qml" "readonly property bool masked: GlobalConfig.appearance.blurMask && ir >= 1" "fillets only draw with masks enabled"
    assert_contains "$qml" "readonly property real bottom: bY + bH" "edge snapping references the panel bottom"
    assert_contains "$qml" "ellipseX: Math.floor(root.right)" "top-right fillet snaps its cut-out to the edge"
    assert_contains "$qml" "ellipseX: Math.floor(root.bX - root.ir * 2)" "bottom-left fillet snaps its cut-out to the edge"
    assert_not_contains "$qml" "getWVal(" "inverted corners must not fan out into strip Regions"
    assert_not_contains "$qml" "blurQuality" "native ellipses need no step count"
    count="$(grep -c 'BlurFillet {' "$BLUR_DIR/BlurInvertedCorners.qml")"
    assert_eq "8" "$count" "each edge corner gets one fillet"
    assert_contains "$fillet" "shape: RegionShape.Ellipse" "fillets cut with a native ellipse"
    assert_contains "$fillet" "intersection: Intersection.Subtract" "the ellipse is subtracted from the fillet box"
}

test_rounded_region_helper_serves_the_corner_cutout() {
    local helper content appearance
    helper="$(cat "$BLUR_DIR/RoundedRegion.qml")"
    content="$(cat "$CONTENT_WINDOW")"
    appearance="$(cat "$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/AppearancePage.qml")"

    assert_contains "$helper" "readonly property real rTL: Math.min(rTop, rLeft)" "the helper computes the effective corner radii"
    assert_contains "$helper" "topLeftRadius: (active && rTL >= 1) ? rTL : 0" "the helper uses native Region radii"
    assert_contains "$content" "RoundedRegion {" "ContentWindow uses the rounded Region for its corner cut-out"
    assert_contains "$content" "active: GlobalConfig.appearance.blurMask" "the corner cut-out follows the mask setting"
    assert_not_contains "$appearance" "Blur corner quality" "the obsolete blur quality control is removed from settings"
}

test_launcher_blur_anchor_follows_its_clamped_side_edge() {
    local panels
    panels="$REPO_ROOT/shell/modules/drawers/Panels.qml"

    assert_file_contains "$panels" 'property string hAnchor: root.launcherHorizontalAnchor(launcher.x, launcher.width, root.width, bar.position, root.launcherAtOsLogo)' \
        "the launcher blur anchor must follow where the launcher is actually pinned"

    check_qml_function "the launcher blur anchor follows clamped side edges" "$panels" launcherHorizontalAnchor '
const anchor = launcherHorizontalAnchor;
assert.equal(anchor(0, 630, 1675, "bottom", true), "left", "left-clamped launcher anchors to the left border");
assert.equal(anchor(1045, 630, 1675, "bottom", true), "right", "right-clamped launcher anchors to the right border");
assert.equal(anchor(500, 630, 1675, "bottom", true), "none", "launcher with room on both sides stays detached");
assert.equal(anchor(0, 630, 630, "bottom", true), "both", "full-width launcher anchors to both borders");
assert.equal(anchor(0, 630, 1675, "left", true), "left", "vertical bar keeps its side anchor");
assert.equal(anchor(0, 630, 1675, "bottom", false), "center", "a launcher not at the OS logo stays centered");
'
}

test_content_window_blob_drawers_and_context_menu_blur_masks() {
    local qml
    qml="$(cat "$CONTENT_WINDOW")"

    local inverted_count
    inverted_count="$(printf '%s\n' "$qml" | grep -c 'invertedRadius: .*isIsland ? 0 : Config\.border\.smoothing')"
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
