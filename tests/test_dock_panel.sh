#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INTERACTIONS="$REPO_ROOT/shell/modules/drawers/Interactions.qml"
REGIONS="$REPO_ROOT/shell/modules/drawers/Regions.qml"
PANELS="$REPO_ROOT/shell/modules/drawers/Panels.qml"
DOCK_WRAPPER="$REPO_ROOT/shell/modules/dock/DockWrapper.qml"
CLIP_WRAPPER="$REPO_ROOT/shell/modules/bar/popouts/ClipWrapper.qml"
DOCK_ITEM="$REPO_ROOT/shell/components/widgets/DockItem.qml"
DOCK_MANAGER="$REPO_ROOT/shell/services/DockManager.qml"
DOCK_TILES="$REPO_ROOT/shell/services/DockTiles.js"
DOCK_STATE="$REPO_ROOT/shell/services/DockState.js"
DOCK_GEOMETRY="$REPO_ROOT/shell/services/DockGeometry.js"
export DOCK_STATE
WINICONS="$REPO_ROOT/shell/services/WinIcons.qml"
BAR_DOCK="$REPO_ROOT/shell/modules/bar/components/Dock.qml"
DOCK_HOVER="$REPO_ROOT/shell/modules/bar/popouts/DockHover.qml"
EXCLUSIONS="$REPO_ROOT/shell/modules/drawers/Exclusions.qml"
LAUNCHER_MENU="$REPO_ROOT/shell/modules/launcher/items/AppContextMenu.qml"
NEXUS_APP_INFO="$REPO_ROOT/shell/modules/nexus/pages/apps/AppInfo.qml"
DESKTOP_MENU="$REPO_ROOT/shell/modules/background/DesktopIconContextMenu.qml"

check_tiles() { check_js "$1" "$DOCK_TILES" DockTiles "$2"; }

dock_state_loader() {
    cat <<'EOF'
const stateSrc = fs.readFileSync(process.env.DOCK_STATE, "utf8").replace(/^\.pragma library$/m, "");
const stateKeys = [...stateSrc.matchAll(/^(?:function|var) (\w+)/gm)].map(m => m[1]);
globalThis.DockState = new Function(stateSrc + "\nreturn {" + stateKeys.join(",") + "};")();
EOF
}

have_node() {
    command -v node >/dev/null 2>&1
}

test_dock_interaction_area_is_bounded_to_panel_geometry() {
    local interactions
    interactions="$(cat "$INTERACTIONS")"

    assert_contains "$interactions" 'function inDockPanelArea(x: real, y: real, requireVisible = false): bool' \
        "Interactions must test whether coordinates fall inside the dock panel bounds"
    assert_contains "$interactions" 'x >= dockPanel.x && x <= dockPanel.x + dockPanel.width' \
        "interaction check must clamp horizontal reach to panel bounds"
    assert_contains "$interactions" 'y >= dockPanel.y && y <= dockPanel.y + dockPanel.height' \
        "interaction check must clamp vertical reach to panel bounds"
    assert_contains "$interactions" 'const thickness = Math.max(Config.border.thickness, Config.dockPanel.dragThreshold, 20);' \
        "hidden dock interaction area must limit reach so clicks elsewhere on screen dismiss open drawers"
}

test_regions_input_mask_subtracts_only_bounded_dock_area() {
    local regions
    regions="$(cat "$REGIONS")"

    assert_contains "$regions" 'if (root.dockPanel.visible) return root.dockPanel.width;' \
        "input region subtraction must use visible dock width"
    assert_contains "$regions" 'if (root.dockPanel.visible) return root.dockPanel.height;' \
        "input region subtraction must use visible dock height"
    assert_contains "$regions" 'return root.Config.dockPanel.showOnHover ? root.edgeExtent(root.Config.dockPanel.dragThreshold) : 0;' \
        "hidden dock input subtraction must collapse to edge reveal extent"
    assert_contains "$regions" 'intersection: Intersection.Subtract' \
        "dock region must subtract from the drawer mask so clicks reach the dock panel"
}

test_drawer_offsets_and_thickness_honor_dock_visibility() {
    local panels wrapper
    panels="$(cat "$PANELS")"
    wrapper="$(cat "$DOCK_WRAPPER")"

    assert_contains "$panels" 'dockLeftOffset: (dockPanel && dockPanel.position === "left" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0' \
        "drawer offsets on the left must honor dock visibility"
    assert_contains "$panels" 'dockRightOffset: (dockPanel && dockPanel.position === "right" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0' \
        "drawer offsets on the right must honor dock visibility"
    assert_contains "$panels" 'dockTopOffset: (dockPanel && dockPanel.position === "top" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0' \
        "drawer offsets on the top must honor dock visibility"
    assert_contains "$panels" 'dockBottomOffset: (dockPanel && dockPanel.position === "bottom" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0' \
        "drawer offsets on the bottom must honor dock visibility"

    assert_contains "$wrapper" 'readonly property int visualThickness: !disabled && (Config.dockPanel.persistent || visibilities.dockPanel || shouldBeVisible || root.visible)' \
        "dock visual thickness must be conditional on visibility and persistent configuration"
    assert_contains "$wrapper" 'readonly property int exclusiveZone: Config.dockPanel.reserveSpace' \
        "dock exclusion zone must respect reserveSpace setting"
}

test_dock_popouts_deform_with_lamp_effect_and_clamp_to_panel() {
    local clip
    clip="$(cat "$CLIP_WRAPPER")"

    assert_contains "$clip" 'readonly property bool isLampActive: !content.isDetached && (isHorizontal ? (effectivePanelWidth < content.nonAnimWidth) : (panelHeight < content.nonAnimHeight))' \
        "popout lamp animation must activate when panel length is narrower than popout dimension"
    assert_contains "$clip" 'readonly property real lampScaleX:' \
        "popout lamp effect must compute horizontal scale interpolation"
    assert_contains "$clip" 'readonly property real lampScaleY:' \
        "popout lamp effect must compute vertical scale interpolation"
    assert_contains "$clip" 'const minX = Math.max(0, panelLeft);' \
        "popout target position must clamp to panel left bound"
    assert_contains "$clip" 'const maxX = Math.min(parent.width - content.nonAnimWidth, effectivePanelRight - content.nonAnimWidth);' \
        "popout target position must clamp to effective panel right bound to prevent overhang"
    assert_contains "$clip" 'content.sourcePanel = "";' \
        "sourcePanel tracking must reset when popout offset scale closes"
}

test_dock_item_magnification_uses_fast_spatial_motion_token() {
    local item
    item="$(cat "$DOCK_ITEM")"

    assert_contains "$item" 'Behavior on currentScale {' \
        "dock item magnification scale must be smoothly animated"
    assert_contains "$item" 'type: Anim.FastSpatial' \
        "dock item magnification animation must strictly follow motion policy tokens"
    assert_not_contains "$item" 'duration: 120' \
        "dock item magnification must never use literal durations"
}

test_dock_item_badges_query_by_app_class_with_id_fallback() {
    local item
    item="$(cat "$DOCK_ITEM")"

    assert_contains "$item" 'LauncherEntry.forApp(root.tile.appClass || root.tile.id)' \
        "dock item badges must query by appClass before per-window id to resolve launcher entry"
}

test_dock_state_chooses_active_screen_and_activation_tile() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_js "active screen prefers cursor, then focused screen, then the first screen" "$DOCK_STATE" DockState '
const screens = ["DP-1", "HDMI-1"];
assert.strictEqual(DockState.activeScreen(screens, "HDMI-1", "DP-1"), "HDMI-1");
assert.strictEqual(DockState.activeScreen(screens, "missing", "DP-1"), "DP-1");
assert.strictEqual(DockState.activeScreen(screens, "", ""), "DP-1");
assert.strictEqual(DockState.activeScreen([], "", ""), "");
assert.strictEqual(DockState.tileAtIndex([{id: "a"}, {id: "b"}], 1).id, "b");
assert.strictEqual(DockState.tileAtIndex([{id: "a"}], 2), null);
'
}

test_activate_index_uses_the_active_screens_dock() {
    have_node || { skip_test "node is not installed"; return 0; }

    local loader
    loader="$(dock_state_loader)"
    check_qml_function "Mod+1..9 selects the tile on the active screen, not the primary one" \
        "$DOCK_MANAGER" activateIndex "$loader"'
globalThis.root = {
    configuredDock: "bar",
    _activeScreen: () => "HDMI-1",
    _key: (screen, source) => source + "|" + screen
};
globalThis._screens = {
    "bar|DP-1": { tiles: [{id: "primary"}] },
    "bar|HDMI-1": { tiles: [{id: "first"}, {id: "second"}] }
};
let activated = null;
globalThis.activate = tile => { activated = tile; };
activateIndex(1);
assert.strictEqual(activated.id, "second");
'
}

test_dock_state_reorder_pin_and_launch_are_pure_transitions() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_js "reorder, pinning and launch expiry are pure state transitions" "$DOCK_STATE" DockState '
const tiles = [
    {id: "a", isPinned: true},
    {id: "b", isPinned: false},
    {id: "c", isPinned: true}
];
const moved = DockState.reorderMove(tiles, 0, 2);
assert.deepStrictEqual(moved.map(t => t.id), ["b", "c", "a"]);
assert.deepStrictEqual(DockState.pinnedIds(moved), ["c", "a"]);
assert.strictEqual(DockState.orderChanged(["a", "c"], DockState.pinnedIds(moved)), true);
assert.strictEqual(DockState.orderChanged(["a", "c"], ["a", "c"]), false);
assert.strictEqual(DockState.reorderMove(tiles, 0, 0), null);
assert.strictEqual(DockState.reorderMove(tiles, 0, 9), null);

const matches = (pattern, id) => pattern === id || pattern.replace(".desktop", "") === id.replace(".desktop", "");
assert.strictEqual(DockState.isPinned(["a.desktop"], "a", matches), true);
assert.deepStrictEqual(DockState.pin(["a.desktop"], "b.desktop", matches), ["a.desktop", "b.desktop"]);
assert.deepStrictEqual(DockState.unpin(["a.desktop", "b.desktop"], "a", matches), ["b.desktop"]);

const launched = DockState.trackLaunch({}, {}, "app", 1000);
assert.strictEqual(launched.launching.app, true);
assert.strictEqual(launched.timestamps.app, 1000);
const expired = DockState.expireLaunching(launched.launching, launched.timestamps, 17000, 15000);
assert.strictEqual(expired.changed, true);
assert.strictEqual(expired.launching.app, undefined);
assert.strictEqual(expired.timestamps.app, undefined);
'
}

test_dock_geometry_clamps_scroll_and_builds_minimize_rects() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_js "scroll clamping and minimize rectangles are pure geometry" "$DOCK_GEOMETRY" DockGeometry '
assert.strictEqual(DockGeometry.maxScroll(100, 80, 40), 60);
assert.strictEqual(DockGeometry.maxScroll(20, 80, 100), 0);
assert.strictEqual(DockGeometry.primaryDelta({x: 1, y: 2}, false), 2);
assert.strictEqual(DockGeometry.primaryDelta({x: 1, y: 2}, true), 2);
assert.strictEqual(DockGeometry.pixelScrollTarget(100, 20, 90), 80);
assert.strictEqual(DockGeometry.wheelScrollTarget(0, -120, 56, 100), 56);

const view = {
    contentX: 100, contentY: 0,
    contentWidth: 500, contentHeight: 100,
    width: 100, height: 100
};
const anim = {
    running: false, from: 0, to: 0, starts: 0, stops: 0,
    start() { this.starts++; this.running = true; },
    stop() { this.stops++; this.running = false; }
};
assert.strictEqual(DockGeometry.scrollByWheel(view, anim, true, 500, 56, {x: 0, y: -120}, {x: 0, y: 0}), false);
assert.strictEqual(anim.from, 100);
assert.strictEqual(anim.to, 156);
assert.strictEqual(anim.starts, 1);
assert.strictEqual(anim.stops, 1);
assert.strictEqual(view.contentX, 100);
assert.strictEqual(DockGeometry.scrollByWheel(view, anim, true, 500, 56, {x: 0, y: -120}, {x: 0, y: 0}), false);
assert.strictEqual(anim.to, 212);
assert.strictEqual(DockGeometry.scrollByWheel(view, anim, true, 500, 56, {x: 0, y: 0}, {x: 60, y: 0}), true);
assert.strictEqual(view.contentX, 40);
assert.strictEqual(anim.running, false);
assert.strictEqual(DockGeometry.scrollByWheel(view, anim, true, 500, 56, {x: 0, y: 0}, {x: 0, y: 0}), false);
assert.strictEqual(DockGeometry.scrollByWheel(view, anim, false, 100, 56, {x: 0, y: -120}, {x: 0, y: 0}), false);
assert.strictEqual(view.contentY, 0);

view.contentX = 450;
DockGeometry.clampScroll(view, true, 500);
assert.strictEqual(view.contentX, 400);
view.contentX = 120;
DockGeometry.clampScroll(view, true, 500);
assert.strictEqual(view.contentX, 120);

const layout = {
    itemSize: 48,
    spacing: 8,
    scrolled: 0,
    span: 200,
    isHorizontal: true,
    originX: 100,
    originY: 10,
    winWidth: 800,
    winHeight: 600
};
assert.deepStrictEqual(DockGeometry.minimizeRect(0, {...layout, position: "bottom", edgeAnchor: false}),
    {x: 100, y: 10, w: 48, h: 590});
assert.deepStrictEqual(DockGeometry.minimizeRect(0, {...layout, position: "top", edgeAnchor: false}),
    {x: 100, y: 0, w: 48, h: 58});
assert.deepStrictEqual(DockGeometry.minimizeRect(0, {...layout, position: "left", edgeAnchor: false}),
    {x: 0, y: 10, w: 148, h: 48});
assert.deepStrictEqual(DockGeometry.minimizeRect(0, {...layout, position: "right", edgeAnchor: false}),
    {x: 100, y: 10, w: 700, h: 48});
assert.deepStrictEqual(DockGeometry.minimizeRect(0, {...layout, position: "right", edgeAnchor: true}),
    {x: 0, y: 10, w: 1, h: 48});
assert.deepStrictEqual(DockGeometry.minimizeRect(2, {...layout, scrolled: 100, position: "bottom", edgeAnchor: false}),
    {x: 112, y: 10, w: 48, h: 590});
'
}

test_dock_manager_exposes_one_record_per_screen() {
    local manager bar_dock wrapper item
    manager="$(cat "$DOCK_MANAGER")"
    bar_dock="$(cat "$BAR_DOCK")"
    wrapper="$(cat "$DOCK_WRAPPER")"
    item="$(cat "$DOCK_ITEM")"

    assert_contains "$manager" 'pragma Singleton' \
        "DockManager must be a singleton service"
    assert_contains "$manager" 'function dock(screen: string, source: string): var' \
        "the dock must answer with one record per screen and dock"
    assert_contains "$manager" 'readonly property bool reordering:' \
        "a reorder session must be readable as one flag"
    assert_not_contains "$manager" 'function modelFor(' \
        "the per-fact accessors must be gone"
    assert_not_contains "$manager" 'modelUpdateTrigger' \
        "tiles are replaced, so no invalidation counter is needed"
    assert_contains "$manager" 'function tileFor(screen: string, id: string, source: string): var' \
        "the dock must resolve a tile by its id"
    assert_contains "$item" 'DockManager.tileFor(' \
        "the delegate must ask for its own tile"
    assert_not_contains "$item" '.tiles[index]' \
        "the delegate must not read the tile at its index"

    assert_contains "$bar_dock" 'DockItem {' \
        "bar dock must delegate tile rendering to shared DockItem component"
    assert_contains "$bar_dock" 'model: DockManager.dock(root.screenName, "bar").model' \
        "bar dock must read the bar record of its screen"
    assert_contains "$wrapper" 'model: DockManager.dock(root.screen.name, "dockPanel").model' \
        "dock panel must read the panel record of its screen"
    assert_not_contains "$bar_dock" 'activeIndicators: Config.bar.dock' \
        "bar dock must not reference obsolete Config.bar.dock properties"
}

test_the_two_docks_keep_their_own_tiles() {
    local manager
    manager="$(cat "$DOCK_MANAGER")"

    assert_contains "$manager" 'function _pinnedAppsFor(source: string): var' \
        "pinned apps must be read for the dock that asks, not for whichever dock is enabled"
    assert_contains "$manager" 'function _groupingFor(source: string): int' \
        "window grouping must be read for the dock that asks"
    assert_contains "$manager" 'function _currentDesktopOnlyFor(source: string): bool' \
        "the desktop filter must be read for the dock that asks"
    assert_not_contains "$manager" 'readonly property var _pinnedApps:' \
        "one global pinned list would let one dock rewrite the other's order"
    assert_contains "$manager" 'return `${root.dockId(source)}|${screen || ""}`;' \
        "each dock's tiles must be stored under their own key"
    assert_contains "$manager" 'return source === "bar" || source === "dockPanel" ? source : root.configuredDock;' \
        "a dock must be named with the popout source the rest of the shell already uses"
    assert_not_contains "$manager" 'return "panel";' \
        "a third name for the floating dock would need translating at every call"
    assert_not_contains "$manager" '_watchGrouping' \
        "change detection must not be encoded as arithmetic on config values"
}

test_a_surface_without_a_dock_names_the_configured_one() {
    local manager menu app_info desktop_menu
    manager="$(cat "$DOCK_MANAGER")"
    menu="$(cat "$LAUNCHER_MENU")"
    app_info="$(cat "$NEXUS_APP_INFO")"
    desktop_menu="$(cat "$DESKTOP_MENU")"

    assert_contains "$manager" 'readonly property string configuredDock:' \
        "the dock a context-free surface means must be stated once, not inferred"
    assert_contains "$manager" 'return source === "bar" || source === "dockPanel" ? source : root.configuredDock;' \
        "a missing dock context must resolve through the one named rule"

    assert_contains "$menu" 'DockManager.isPinned(app.id, DockManager.configuredDock)' \
        "the launcher menu must ask the configured dock whether the app is pinned"
    assert_contains "$menu" 'DockManager.pinApp(root.app.id, DockManager.configuredDock)' \
        "the launcher menu must pin to a named dock"
    assert_contains "$menu" 'DockManager.unpinApp(root.app.id, DockManager.configuredDock)' \
        "the launcher menu must unpin from a named dock"

    assert_contains "$app_info" 'DockManager.pinnedByPattern(app.id, DockManager.configuredDock)' \
        "nexus must report regex pins for a named dock"
    assert_contains "$app_info" 'DockManager.isPinned(root.app.id, DockManager.configuredDock)' \
        "nexus must read the pin state of a named dock"
    assert_contains "$app_info" 'DockManager.pinApp(root.app.id, DockManager.configuredDock)' \
        "nexus must pin to a named dock"
    assert_contains "$app_info" 'DockManager.unpinApp(root.app.id, DockManager.configuredDock)' \
        "nexus must unpin from a named dock"

    assert_contains "$desktop_menu" 'DockManager.isPinned(appEntry.id, DockManager.configuredDock)' \
        "the desktop menu must read the pin state of a named dock"
    assert_contains "$desktop_menu" 'DockManager.pinApp(appEntry.id, DockManager.configuredDock)' \
        "the desktop menu must pin to a named dock"
    assert_contains "$desktop_menu" 'DockManager.unpinApp(appEntry.id, DockManager.configuredDock)' \
        "the desktop menu must unpin from a named dock"
}

test_tiles_keep_the_order_and_follow_pinned_changes() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_tiles "the order the user saw survives a rebuild, and a changed pin list drops it" '
const pinned = [{ id: "a.desktop" }, { id: "b.desktop" }];
const spec = {
    toplevels: [{ class: "c", address: "w1", pid: 1 }],
    pinned: pinned,
    grouping: "combined",
    launching: {},
    matches: () => false,
    resolve: c => ({ entry: { id: c + ".desktop" }, iconName: c })
};
const kept = DockTiles.build(Object.assign({}, spec, { previous: ["a.desktop", "b.desktop", "c"] }));
assert.deepStrictEqual(kept.tiles.map(t => t.id), ["a.desktop", "b.desktop", "c"]);
const changed = DockTiles.build(Object.assign({}, spec, { previous: ["b.desktop", "a.desktop", "c"] }));
assert.deepStrictEqual(changed.tiles.map(t => t.id), ["a.desktop", "b.desktop", "c"]);'
}

test_grouping_modes_decide_how_windows_join_pinned_tiles() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_tiles "combined joins, pinnedFirst caps the pinned tile, ungrouped separates every window" '
const pinned = [{ id: "a.desktop" }];
const wins = [{ class: "a", address: "w1", pid: 1 }, { class: "a", address: "w2", pid: 1 }];
const base = {
    pinned: pinned,
    previous: [],
    launching: {},
    matches: (cls, tile) => cls === tile.appClass,
    resolve: c => ({ entry: null, iconName: c })
};
const combined = DockTiles.build(Object.assign({}, base, { toplevels: wins, grouping: "combined" }));
assert.strictEqual(combined.tiles.length, 1);
assert.strictEqual(combined.tiles[0].toplevels.length, 2);
const pinnedFirst = DockTiles.build(Object.assign({}, base, { toplevels: wins, grouping: "pinnedFirst" }));
assert.deepStrictEqual(pinnedFirst.tiles.map(t => t.id), ["a.desktop", "a#w2"]);
const ungrouped = DockTiles.build(Object.assign({}, base, { toplevels: wins, grouping: "ungrouped" }));
assert.deepStrictEqual(ungrouped.tiles.map(t => t.id), ["a.desktop", "a#w1", "a#w2"]);'
}

test_launching_and_focus_are_snapshotted_on_the_tile() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_tiles "a window clears launching, and focus is part of what the dock draws" '
const pinned = [{ id: "c.desktop" }];
const spec = {
    toplevels: [],
    pinned: pinned,
    grouping: "combined",
    previous: [],
    matches: () => true,
    resolve: () => ({})
};
const launching = DockTiles.build(Object.assign({}, spec, { launching: { c: true } }));
assert.strictEqual(launching.tiles[0].isLaunching, true);
assert.strictEqual(launching.launching.c, true);
const running = DockTiles.build(Object.assign({}, spec, {
    toplevels: [{ class: "c", address: "w1", pid: 2, focused: true }],
    launching: { c: true }
}));
assert.strictEqual(running.tiles[0].isLaunching, false);
assert.strictEqual(running.tiles[0].focused, true);
assert.strictEqual(running.launching.c, undefined);
const unfocused = DockTiles.build(Object.assign({}, spec, {
    toplevels: [{ class: "c", address: "w3", pid: 2 }]
}));
const focusedByActive = DockTiles.build(Object.assign({}, spec, {
    toplevels: [{ class: "c", address: "w3", pid: 2 }],
    activeAddress: "w3"
}));
assert.notStrictEqual(DockTiles.signatureOf(unfocused.tiles), DockTiles.signatureOf(focusedByActive.tiles));'
}

test_dock_hover_preview_tracks_source_panel() {
    local hover
    hover="$(cat "$DOCK_HOVER")"

    assert_contains "$hover" 'root.popouts.sourcePanel' \
        "dock hover preview must track whether summoned by bar or floating dock"
}

test_exclusions_do_not_double_count_border_on_dock_edge() {
    local exclusions
    exclusions="$(cat "$EXCLUSIONS")"

    assert_contains "$exclusions" 'dockPanelPosition === "bottom" ? (root.dockPanel && !root.dockPanel.disabled ? root.dockPanel.exclusiveZone : defaultBorderExclusion) : defaultBorderExclusion' \
        "bottom exclusion must not unconditionally add defaultBorderExclusion to dockPanel exclusive zone"
    assert_contains "$exclusions" 'dockPanelPosition === "top" ? (root.dockPanel && !root.dockPanel.disabled ? root.dockPanel.exclusiveZone : defaultBorderExclusion) : defaultBorderExclusion' \
        "top exclusion must not unconditionally add defaultBorderExclusion to dockPanel exclusive zone"
    assert_contains "$exclusions" 'dockPanelPosition === "left" ? (root.dockPanel && !root.dockPanel.disabled ? root.dockPanel.exclusiveZone : defaultBorderExclusion) : defaultBorderExclusion' \
        "left exclusion must not unconditionally add defaultBorderExclusion to dockPanel exclusive zone"
    assert_contains "$exclusions" 'dockPanelPosition === "right" ? (root.dockPanel && !root.dockPanel.disabled ? root.dockPanel.exclusiveZone : defaultBorderExclusion) : defaultBorderExclusion' \
        "right exclusion must not unconditionally add defaultBorderExclusion to dockPanel exclusive zone"
    assert_not_contains "$exclusions" '+ (dockPanelPosition === "bottom" ? dockPanelThickness : 0)' \
        "bottom exclusion must not add dock thickness on top of default border exclusion"
}

test_dock_item_uses_anchor_changes_to_avoid_stale_anchors() {
    local item
    item="$(cat "$DOCK_ITEM")"

    assert_contains "$item" 'AnchorChanges {' \
        "dock item must use AnchorChanges to cleanly detach stale anchors across position transitions"
    assert_contains "$item" 'anchors.horizontalCenter: iconContainer.horizontalCenter' \
        "dock indicators must anchor their horizontal center to iconContainer"
    assert_not_contains "$item" 'anchors.bottom: (root.isHorizontal && root.position === "bottom") ? root.bottom : undefined' \
        "delegateItem must not use ternary anchor bindings to undefined"
    assert_not_contains "$item" 'bottom: (root.position === "bottom" || root.position === "top") ? (root.position === "top" ? undefined : parent.bottom) : undefined' \
        "indicatorContainer must not use ternary anchor bindings to undefined"
}

test_a_steam_launcher_icon_does_not_hide_the_game_icon() {
    local winicons manager
    winicons="$(cat "$WINICONS")"
    manager="$(cat "$DOCK_MANAGER")"

    assert_contains "$winicons" 'function isPlaceholderIcon(entry: var): bool' \
        "the bare Steam icon Steam writes into a game launcher must be recognised as a placeholder"
    assert_contains "$winicons" 'return String(entry.icon).toLowerCase() === "steam";' \
        "only that plain icon is a placeholder, a steam_icon_<appid> keeps its meaning"
    assert_contains "$winicons" 'if (root.isPlaceholderIcon(entry)) {' \
        "a placeholder has to be handled before the launcher icon is returned"
    assert_contains "$winicons" 'return named || Quickshell.iconPath(entry.icon, "application-x-executable");' \
        "the placeholder must stay the last resort instead of turning into a generic icon"
    assert_contains "$manager" 'if (!entry || WinIcons.isPlaceholderIcon(entry))' \
        "the dock must ask for the window icon even when a launcher was resolved"
}

test_dock_item_does_not_dismiss_preview_on_icon_exit() {
    local item bar
    item="$(cat "$DOCK_ITEM")"
    bar="$(cat "$REPO_ROOT/shell/modules/bar/Bar.qml")"

    assert_contains "$item" 'onEntered: root.openDockHover()' \
        "hovering a dock item must open its preview popout"
    assert_not_contains "$item" 'onExited:' \
        "leaving a dock icon must not close dockhover before the pointer can reach the preview"
    assert_contains "$bar" 'popouts.currentName === "dockhover"' \
        "bar hover routing must keep dockhover open when the pointer moves toward the preview"
}

test_dock_launcher_tile_adapts_to_vertical_bar() {
    local dock
    dock="$(cat "$REPO_ROOT/shell/modules/bar/components/Dock.qml")"

    assert_contains "$dock" 'columns: bar.isHorizontal ? 9999 : 1' \
        "dock grid must arrange items in a row horizontally and a column vertically"
    assert_contains "$dock" 'active: root.launcherShown' \
        "dock launcher tile loader must unload when hidden so Grid removes its slot and spacing"
    assert_contains "$dock" 'width: active ? container.itemSize : 0' \
        "dock launcher tile loader must reserve itemSize width inside Grid"
    assert_contains "$dock" 'height: active ? container.itemSize : 0' \
        "dock launcher tile loader must reserve itemSize height inside Grid"
    assert_contains "$dock" 'implicitWidth: container.itemSize' \
        "dock launcher tile must expose implicitWidth for Loader sizing"
    assert_contains "$dock" 'implicitHeight: container.itemSize' \
        "dock launcher tile must expose implicitHeight for Loader sizing"
}

# A dock lists the windows of its own monitor unless allMonitors is on, and while
# currentDesktopOnly is on each window is judged by the desktop its own monitor shows.
test_all_monitors_decides_which_windows_a_dock_lists() {
    have_node || { skip_test "node is not installed"; return 0; }

    check_qml_function "all monitors widens the list, and current desktop still applies per monitor" \
        "$DOCK_MANAGER" _selectToplevels '
const activeByOutput = {"DP-1": 1, "HDMI-1": 2};
globalThis.Kwin = {
    activeWorkspaceFor: name => activeByOutput[name] || 1,
    isWindowOnWorkspace: (win, ws) => win.workspace === ws,
    filterWindows: (list, ws, screenName, includeAll) => list.filter(w => {
        if (ws !== undefined && ws !== null && !globalThis.Kwin.isWindowOnWorkspace(w, ws, includeAll))
            return false;
        if (screenName && w.output && w.output !== screenName)
            return false;
        return true;
    })
};
const ids = wins => wins.map(w => w.id).join(",");
const windows = [
    {id: "a", output: "DP-1", workspace: 1},
    {id: "b", output: "HDMI-1", workspace: 1},
    {id: "c", output: "HDMI-1", workspace: 2},
    {id: "d", workspace: 3}
];

assert.strictEqual(ids(_selectToplevels(windows, "DP-1", 2, false, false)), "a,d",
    "off keeps the dock on its own monitor");
assert.strictEqual(ids(_selectToplevels(windows, "DP-1", 2, true, false)), "a,b,c,d",
    "on lists every monitor");
assert.strictEqual(ids(_selectToplevels(windows, "DP-1", 2, true, true)), "a,c",
    "on current desktop only, a window counts on the desktop its own monitor shows");
assert.strictEqual(ids(_selectToplevels(windows, "DP-1", 2, false, true)), "a",
    "off all monitors, current desktop only still drops other monitors and desktops");
assert.strictEqual(ids(_selectToplevels(windows, "DP-1", 1, true, false)), "a,b,c,d",
    "a single screen never narrows by monitor");'
}

test_all_monitors_defaults_off_for_both_docks() {
    local manager bar_cfg dock_cfg bar_page panel_page
    manager="$(cat "$DOCK_MANAGER")"
    bar_cfg="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/barconfig.hpp")"
    dock_cfg="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/dockconfig.hpp")"
    bar_page="$(cat "$REPO_ROOT/shell/modules/nexus/pages/panels/taskbar/BarDock.qml")"
    panel_page="$(cat "$REPO_ROOT/shell/modules/nexus/pages/panels/DockPanel.qml")"

    assert_contains "$bar_cfg" 'CONFIG_PROPERTY(bool, allMonitors, false)' \
        "bar.dock.allMonitors must default off, keeping the per-monitor list"
    assert_contains "$dock_cfg" 'CONFIG_PROPERTY(bool, allMonitors, false)' \
        "dockPanel.allMonitors must default off, keeping the per-monitor list"
    assert_contains "$bar_page" 'pageKey: "dockPanel"' \
        "the taskbar dock page must link to the dock panel settings page"
    assert_contains "$panel_page" 'windowMgmtRow.setSetting("allMonitors", checked)' \
        "the dock panel settings must offer the all monitors toggle for both docks"
    assert_contains "$manager" 'function _allMonitorsFor(source: string): bool' \
        "the dock manager must read allMonitors per dock, like the other dock settings"
    assert_contains "$manager" 'GlobalConfig.bar.dock.allMonitors,' \
        "toggling the bar dock's allMonitors must schedule a rebuild"
    assert_contains "$manager" 'GlobalConfig.dockPanel.allMonitors' \
        "toggling the dock panel's allMonitors must schedule a rebuild"
}

test_label_opened_only_wiring_and_relayout() {
    local item bar_dock dock_wrapper panel_page bar_cfg dock_cfg
    item="$(cat "$REPO_ROOT/shell/components/widgets/DockItem.qml")"
    bar_dock="$(cat "$REPO_ROOT/shell/modules/bar/components/Dock.qml")"
    dock_wrapper="$(cat "$REPO_ROOT/shell/modules/dock/DockWrapper.qml")"
    panel_page="$(cat "$REPO_ROOT/shell/modules/nexus/pages/panels/DockPanel.qml")"
    bar_cfg="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/barconfig.hpp")"
    dock_cfg="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/dockconfig.hpp")"

    assert_contains "$bar_cfg" 'CONFIG_PROPERTY(bool, labelOpenedOnly, true)' \
        "bar.dock.labelOpenedOnly defaults on"
    assert_contains "$dock_cfg" 'CONFIG_PROPERTY(bool, labelOpenedOnly, true)' \
        "dockPanel.labelOpenedOnly defaults on"
    assert_contains "$bar_dock" 'labelOpenedOnly: Config.bar.dock.labelOpenedOnly' \
        "bar dock must pass labelOpenedOnly to DockItem"
    assert_contains "$dock_wrapper" 'labelOpenedOnly: Config.dockPanel.labelOpenedOnly' \
        "dock panel must pass labelOpenedOnly to DockItem"
    assert_contains "$item" 'if (root.labelOpenedOnly && tops.length === 0)' \
        "DockItem must hide labels on closed apps when labelOpenedOnly is enabled"
    assert_contains "$bar_dock" 'Flickable {' \
        "bar dock must use Flickable + Grid instead of horizontal ListView so variable widths never overlap"
    assert_contains "$bar_dock" 'id: itemsGrid' \
        "bar dock must pack items synchronously in a Grid positioner"
    assert_contains "$dock_wrapper" 'Flickable {' \
        "dock panel must use Flickable + Grid instead of horizontal ListView so variable widths never overlap"
    assert_contains "$dock_wrapper" 'id: itemsGrid' \
        "dock panel must pack items synchronously in a Grid positioner"
    assert_contains "$panel_page" 'resetProperties: ["labelMode", "labelOpenedOnly"' \
        "DockPanel reset must include labelOpenedOnly"
    assert_contains "$panel_page" 'dst.labelOpenedOnly = src.labelOpenedOnly;' \
        "DockPanel pairing sync must copy labelOpenedOnly"
}

run_tests
