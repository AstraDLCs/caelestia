#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORKSPACE_QML="$REPO_ROOT/shell/modules/bar/components/workspaces/Workspace.qml"

test_the_bite_shaped_material_shapes_are_not_drawn() {
    local qml
    qml="$(cat "$WORKSPACE_QML")"

    local shape
    for shape in Cookie4Sided Cookie6Sided Cookie7Sided Cookie9Sided Cookie12Sided Clover4Leaf Clover8Leaf SoftBurst Ghostish; do
        assert_not_contains "$qml" "MaterialShape.$shape" "a $shape indicator reads as a Pac-Man rather than a workspace"
    done
}

test_the_focused_shape_comes_from_one_pool() {
    local qml
    qml="$(cat "$WORKSPACE_QML")"

    assert_eq "1" "$(printf '%s\n' "$qml" | grep -c 'readonly property list<int> focusShapes: \[')" "the pool of shapes should be defined once"
    assert_eq "2" "$(printf '%s\n' "$qml" | grep -c 'randShape = focusShapes\[Math.floor(Math.random() \* focusShapes.length)\]')" "and drawn from by both the activation and the swipe path"
    assert_contains "$qml" 'wsShape.shape = root.isOccupied ? MaterialShape.Square : MaterialShape.Circle' "while an unfocused workspace keeps the square it occupies and the circle it does not"
}

test_a_workspace_on_another_screen_is_marked_and_dimmed() {
    local qml kwin
    qml="$(cat "$WORKSPACE_QML")"
    kwin="$(cat "$REPO_ROOT/shell/services/Kwin.qml")"

    assert_contains "$qml" 'readonly property bool onOtherMonitor: !Config.bar.workspaces.perMonitor && Kwin.workspaceOnOtherScreen(root.ws, root.screenName)' \
        "the shared workspace strip marks a workspace whose active desktop is on another screen"
    assert_contains "$qml" 'root.onOtherMonitor ? root.offMonitorColour' \
        "and dims its indicator"
    assert_contains "$kwin" 'function workspaceOnOtherScreen(wsId: int, screenName: string): bool' \
        "the ownership check lives in the service, next to the per-output active desktop map"
    assert_contains "$kwin" 'if (name !== screenName && root.activeByOutput[name] === wsId)' \
        "a workspace is on another screen when it is the active one there, not here"
}

test_xwaylandvideobridge_is_filtered_from_kwin_and_workspaces() {
    local kwin workspaces
    kwin="$(cat "$REPO_ROOT/shell/services/Kwin.qml")"
    workspaces="$(cat "$REPO_ROOT/shell/modules/bar/components/workspaces/Workspaces.qml")"

    assert_contains "$kwin" 'function isXwaylandVideoBridge(win: var): bool' \
        "Kwin.qml defines the xwaylandvideobridge helper"
    assert_contains "$kwin" 'readonly property var activeWindow: root.isXwaylandVideoBridge(KWinActiveWindowBridge.activeWindow) ? null : KWinActiveWindowBridge.activeWindow' \
        "activeWindow filters out xwaylandvideobridge"
    assert_contains "$kwin" 'readonly property var lastActiveWindow: root.isXwaylandVideoBridge(KWinActiveWindowBridge.lastActiveWindow) ? null : KWinActiveWindowBridge.lastActiveWindow' \
        "lastActiveWindow filters out xwaylandvideobridge"
    assert_contains "$kwin" 'readonly property var windowList: (KWinActiveWindowBridge.windowList || []).filter(w => !root.isXwaylandVideoBridge(w))' \
        "windowList filters out xwaylandvideobridge"
    assert_contains "$kwin" 'return (KWinActiveWindowBridge.windowsForWorkspace(workspace, includeAll ?? true) || []).filter(w => !root.isXwaylandVideoBridge(w));' \
        "windowsForWorkspace filters out xwaylandvideobridge"
    assert_contains "$kwin" 'if (root.isXwaylandVideoBridge(win))' \
        "isIgnoredWindow treats xwaylandvideobridge as ignored"
    assert_contains "$workspaces" 'if (Kwin.isIgnoredWindow(w))' \
        "Workspaces.qml skips ignored windows when marking workspaces occupied"
}

run_tests
