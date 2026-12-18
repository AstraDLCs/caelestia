pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

StyledRect {
    id: root

    property var entries: []
    property var widgetDelegate: null
    property string zone: "right"

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness
    // The icons are drawn bare unless the tray asks for a background: the surface around
    // them is what the retired status pill looked like, and the bar's own widgets are
    // plain icons now.
    readonly property bool showPill: Config.bar.tray.background
    readonly property int padding: root.showPill ? Tokens.padding.large : 0
    readonly property int spacing: root.showPill ? Tokens.spacing.small : Tokens.spacing.extraSmall

    function widgetAt(barItem: var, x: real, y: real): var {
        const p = layout.mapFromItem(barItem, x, y);
        for (let i = 0; i < widgetItems.count; i++) {
            const child = widgetItems.itemAt(i);
            if (!child || !child.visible)
                continue;
            if (p.x >= child.x && p.x <= child.x + child.width && p.y >= child.y && p.y <= child.y + child.height)
                return child;
        }
        return null;
    }

    function ownPoint(x: real, y: real): point {
        return TrayDrag.toLocal(root.Window.window, x, y);
    }

    function onDragScreen(window: var): bool {
        const mine = root.Window.window;
        if (!window || !mine)
            return false;
        return !window.screen || !mine.screen || window.screen === mine.screen;
    }

    function nearPill(x: real, y: real): bool {
        const own = root.ownPoint(x, y);
        const p = root.mapFromItem(null, own.x, own.y);
        const reach = Math.round(root.barThickness * 0.5);
        return p.x >= -4 && p.y >= -reach && p.x <= root.width + 4 && p.y <= root.height + reach;
    }

    function dropTarget(x: real, y: real): var {
        const own = root.ownPoint(x, y);
        const p = layout.mapFromItem(null, own.x, own.y);
        const along = root.isHorizontal ? p.x : p.y;
        let best = null;
        let bestDist = Infinity;
        for (let i = 0; i < widgetItems.count; i++) {
            const child = widgetItems.itemAt(i);
            if (!child || !child.visible)
                continue;
            const start = root.isHorizontal ? child.x : child.y;
            const size = root.isHorizontal ? child.width : child.height;
            if (along >= start && along <= start + size)
                return child;
            const dist = Math.abs(along - (start + size / 2));
            if (dist < bestDist) {
                bestDist = dist;
                best = child;
            }
        }
        return best;
    }

    function trayDropAt(window: var, x: real, y: real): bool {
        if (!root.visible || !root.onDragScreen(window))
            return false;
        if (TrayDrag.kind === "icon" || !BarWidgets.isContainerAllowed(TrayDrag.widgetId))
            return false;
        return root.nearPill(x, y);
    }

    function trayDrop(source: var, x: real, y: real): void {
        if (!source || source.kind === "icon" || !BarWidgets.isContainerAllowed(source.widgetId))
            return;

        const target = root.dropTarget(x, y);
        const beforeId = target?.id ?? "";
        BarPlacements.setPlacement(source.widgetId, "bar", {
            zone: root.zone,
            beforeId: beforeId,
            inStatusPill: true
        });
    }

    visible: widgetItems.count > 0
    implicitWidth: root.isHorizontal ? (widgetItems.count > 0 ? layout.implicitWidth + root.padding * 2 : 0) : root.barThickness
    implicitHeight: root.isHorizontal ? root.barThickness : (widgetItems.count > 0 ? layout.implicitHeight + root.padding * 2 : 0)
    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, root.showPill ? Config.bar.widgetBackgroundOpacity : 0)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
    clip: true

    Component.onCompleted: TrayDrag.register(root)

    Component.onDestruction: TrayDrag.unregister(root)

    GridLayout {
        id: layout

        anchors.centerIn: parent

        columns: root.isHorizontal ? -1 : 1
        rows: root.isHorizontal ? 1 : -1
        flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
        columnSpacing: root.spacing
        rowSpacing: root.spacing

        Repeater {
            id: widgetItems

            model: root.entries
            delegate: root.widgetDelegate
        }
    }

    StyledRect {
        id: dropMarker

        readonly property bool active: TrayDrag.active && root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y)
        readonly property var slot: dropMarker.active ? root.dropTarget(TrayDrag.pos.x, TrayDrag.pos.y) : null

        visible: root.isHorizontal && dropMarker.active
        width: Tokens.padding.extraSmall
        height: Math.round(root.barThickness * 0.6)
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        color: Colours.palette.m3primary
        x: dropMarker.slot ? Math.round(dropMarker.slot.mapToItem(root, 0, 0).x - root.spacing / 2 - width / 2) : Math.round(root.width / 2 - width / 2)
        y: Math.round((root.height - height) / 2)
    }
}
