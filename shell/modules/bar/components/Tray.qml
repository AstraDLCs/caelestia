pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

Item {
    id: root

    readonly property alias layout: layout
    readonly property alias expandIcon: expandIcon

    readonly property int padding: root.hasBackground && widgetItems.count > 0 ? Tokens.padding.large : (widgetItems.count > 0 ? Tokens.padding.small : 0)
    readonly property int spacing: Tokens.spacing.small

    property var widgetDelegate: null
    property bool showTrayIcons: true
    property string zone: "right"
    property bool expanded: false
    property bool inlineClosing: false
    readonly property bool hasBackground: Config.bar.tray.background
    readonly property bool inlineMode: Config.bar.tray.compact && Config.bar.tray.style === "inline"
    readonly property var inlineExtraEntries: {
        if (Config.bar.tray.compact && (!root.inlineMode || (!root.expanded && !root.inlineClosing)))
            return [];
        const extra = [];
        const seen = {};
        if (root.showTrayIcons) {
            for (const item of TrayRegistry.overflowItems) {
                const key = TrayRegistry.keyOfItem(item);
                const id = TrayRegistry.rowOf(key);
                if (seen[id])
                    continue;
                seen[id] = true;
                extra.push({
                    id: id,
                    kind: "trayItem",
                    key: key,
                    enabled: true,
                    zone: root.zone,
                    systemTray: false,
                    draggable: true
                });
            }
        }
        for (const widget of BarWidgets.overflowWidgets(GlobalConfig.bar)) {
            if (!seen[widget.id])
                extra.push(widget);
        }
        return extra;
    }

    property var popouts
    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness

    readonly property bool hasOverflow: (root.showTrayIcons && TrayRegistry.overflowCount > 0) || BarWidgets.overflowWidgets(GlobalConfig.bar).length > 0
    readonly property bool showArrow: Config.bar.tray.compact && root.hasOverflow

    readonly property real nonAnimHeight: {
        if (isHorizontal)
            return barThickness;
        if (widgetItems.count === 0 && !root.showArrow)
            return 0;
        return arrowInset + arrowSize + arrowGap + layout.implicitHeight + padding * 2;
    }

    readonly property real nonAnimWidth: {
        if (!isHorizontal)
            return barThickness;
        if (widgetItems.count === 0 && !root.showArrow)
            return 0;
        return arrowInset + arrowSize + arrowGap + layout.implicitWidth + padding * 2;
    }

    readonly property real arrowSize: root.showArrow && expandIcon.item ? (root.isHorizontal ? expandIcon.item.implicitWidth : expandIcon.item.implicitHeight) : 0
    readonly property real arrowGap: root.showArrow && expandIcon.item && widgetItems.count > 0 ? root.spacing : 0
    readonly property real arrowInset: root.showArrow ? Tokens.spacing.extraSmall : 0

    function closestChild(repeater: var, x: real, y: real, accept: var): var {
        const own = root.ownPoint(x, y);
        const p = layout.mapFromItem(null, own.x, own.y);
        const along = root.isHorizontal ? p.x : p.y;
        let best = null;
        let bestDist = Infinity;
        for (let i = 0; i < repeater.count; i++) {
            const child = repeater.itemAt(i);
            if (!child || !child.visible)
                continue;
            if (accept && !accept(child))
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

    function dropTarget(id: string, x: real, y: real): var {
        return root.closestChild(widgetItems, x, y, child => child.id !== id);
    }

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

    function arrowHit(barItem: var, pos: real): bool {
        const item = expandIcon.item;
        if (!item)
            return false;
        const center = root.isHorizontal ? item.mapToItem(barItem, item.width / 2, 0).x : item.mapToItem(barItem, 0, item.height / 2).y;
        const size = root.isHorizontal ? item.width : item.height;
        return pos >= center - size / 2 - root.spacing && pos <= center + size / 2 + root.spacing;
    }

    function anchor(): real {
        if (expandIcon.item) {
            return root.isHorizontal
                ? expandIcon.item.mapToItem(null, expandIcon.item.width / 2, 0).x
                : expandIcon.item.mapToItem(null, 0, expandIcon.item.height / 2).y;
        }
        return root.isHorizontal ? root.mapToItem(null, root.width / 2, 0).x : root.mapToItem(null, 0, root.height / 2).y;
    }

    function followBox(): void {
        if (root.popouts && root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow")
            Qt.callLater(() => {
                if (root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow")
                    root.popouts.currentCenter = root.anchor();
            });
    }

    function openOverflow(): void {
        if (!root.popouts)
            return;
        if (root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow")
            return;
        root.popouts.currentName = "trayOverflow";
        root.popouts.currentCenter = root.anchor();
        root.popouts.hasCurrent = true;
    }

    function canOpenOnHover(): bool {
        if (!Config.bar.popouts.tray || root.inlineMode || !root.hasOverflow || TrayDrag.active)
            return false;
        const p = root.popouts;
        if (!p || p.hoverSuppressed || p.isContextPopout || p.sidebarOpen || (p.staysOpen && p.hasCurrent))
            return false;
        return true;
    }

    function openIcons(): void {
        if (!root.popouts)
            return;
        root.popouts.currentName = "trayicons";
        root.popouts.currentCenter = root.isHorizontal ? root.mapToItem(null, root.implicitWidth / 2, 0).x : (root.mapToItem(null, 0, root.implicitHeight / 2).y ?? 0);
        root.popouts.hasCurrent = true;
    }

    function closeEmptyOverflow(): void {
        if (root.popouts && root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow") {
            root.popouts.staysOpen = false;
            root.popouts.hasCurrent = false;
        }
    }

    function toggleOverflow(): void {
        if (!Config.bar.tray.compact)
            return;

        if (root.inlineMode) {
            if (!root.hasOverflow && !root.expanded)
                return;
            root.expanded = !root.expanded;
            return;
        }

        if (!root.popouts)
            return;

        if (root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow") {
            root.popouts.hasCurrent = false;
            return;
        }

        if (!root.hasOverflow)
            return;

        root.openOverflow();
        root.popouts.staysOpen = true;
    }

    function nearTray(x: real, y: real): bool {
        const own = root.ownPoint(x, y);
        const p = root.mapFromItem(null, own.x, own.y);
        const reach = Math.round(root.barThickness * 0.5);
        return p.x >= -4 && p.y >= -reach && p.x <= root.width + 4 && p.y <= root.height + reach;
    }

    function onDragScreen(window: var): bool {
        const mine = root.Window.window;
        if (!window || !mine)
            return false;
        return !window.screen || !mine.screen || window.screen === mine.screen;
    }

    function trayDropAt(window: var, x: real, y: real): bool {
        if (!root.visible || !root.onDragScreen(window))
            return false;
        return root.nearTray(x, y);
    }

    // A drop arrives in screen coordinates, because the box it may be heading for is a
    // different window; the tray turns it into one of its own before using it.
    function ownPoint(x: real, y: real): point {
        return TrayDrag.toLocal(root.Window.window, x, y);
    }

    function trayDrop(source: var, x: real, y: real): void {
        if (!source)
            return;

        const target = root.dropTarget(source.kind === "icon" ? source.key : source.widgetId, x, y);
        const id = source.kind === "icon" ? TrayRegistry.rowOf(source.key) : source.widgetId;
        const beforeId = target?.id ?? "";
        if (source.kind !== "icon") {
            const isTrayRow = TrayRegistry.keyOfRow(id).length > 0;
            BarPlacements.setPlacement(id, isTrayRow ? BarPlacements.trayZone : "bar", {
                zone: isTrayRow ? undefined : root.zone,
                beforeId: beforeId,
                beforeKey: TrayRegistry.keyOfRow(beforeId),
                inStatusPill: false
            });
            if (root.inlineMode)
                root.expanded = true;
            return;
        }
        BarPlacements.setPlacement(id, "bar", {
            zone: root.zone,
            beforeId: beforeId,
            beforeKey: beforeId ? TrayRegistry.keyOfRow(beforeId) : "",
            inStatusPill: false
        });
    }

    visible: implicitWidth > 0 && implicitHeight > 0

    implicitWidth: isHorizontal ? nonAnimWidth : barThickness
    implicitHeight: isHorizontal ? barThickness : nonAnimHeight

    onWidthChanged: root.followBox()
    onHeightChanged: root.followBox()
    onXChanged: root.followBox()
    onYChanged: root.followBox()
    onExpandedChanged: {
        if (root.inlineMode && root.isHorizontal) {
            layoutSlide.stop();
            if (root.expanded) {
                root.inlineClosing = false;
                layout.reveal = 0;
                layoutSlide.to = 1;
                layoutSlide.restart();
            } else if (layout.width > 0) {
                root.inlineClosing = true;
                layoutSlide.to = 0;
                layoutSlide.restart();
            } else {
                root.inlineClosing = false;
                layout.reveal = 0;
            }
        } else {
            layoutSlide.stop();
            root.inlineClosing = false;
            layout.reveal = 1;
        }
    }
    onInlineModeChanged: {
        if (!root.inlineMode) {
            root.expanded = false;
            root.inlineClosing = false;
            layout.reveal = 1;
        }
    }
    onHasOverflowChanged: {
        if (!root.hasOverflow) {
            root.expanded = false;
            if (!TrayDrag.active)
                root.closeEmptyOverflow();
        }
    }

    Component.onCompleted: TrayDrag.register(root)

    Component.onDestruction: TrayDrag.unregister(root)

    Connections {
        function onActiveChanged(): void {
            if (TrayDrag.active) {
                if (Config.bar.tray.compact && !root.inlineMode) {
                    Qt.callLater(() => {
                        if (TrayDrag.active && Config.bar.tray.compact && !root.inlineMode)
                            root.openOverflow();
                    });
                }
            } else if (!root.hasOverflow) {
                root.closeEmptyOverflow();
            }
        }

        target: TrayDrag
    }

    Loader {
        id: expandIcon

        z: 1
        visible: root.showArrow
        active: root.showArrow

        // Placed from the size the tray already counts for it: reading the Loader's own
        // width here made the binding depend on the item it sizes, so loading the arrow
        // mid-evaluation tripped the loop guard and left it over the row's next icons.
        x: root.isHorizontal ? (root.inlineMode ? root.width - root.arrowSize : root.arrowInset) : Math.round((root.width - root.arrowSize) / 2)
        y: root.isHorizontal ? Math.round((root.height - root.arrowSize) / 2) : (root.inlineMode ? root.height - root.arrowSize : root.arrowInset)

        sourceComponent: Item {
            id: arrowContainer

            readonly property real iconDimension: Math.max(arrowIcon.implicitWidth, arrowIcon.implicitHeight)
            readonly property real hitMargin: Tokens.padding.extraSmall
            property bool hovered: false

            implicitWidth: iconDimension
            implicitHeight: iconDimension

            HoverHandler {
                cursorShape: Qt.PointingHandCursor

                onHoveredChanged: {
                    arrowContainer.hovered = hovered;
                    if (hovered && root.canOpenOnHover())
                        root.openOverflow();
                }
            }

            StyledRect {
                anchors.fill: parent
                color: Colours.tPalette.m3surfaceContainer
                radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
                opacity: arrowContainer.hovered ? 0.9 : (root.hasBackground ? Config.bar.widgetBackgroundOpacity : 0)

                Behavior on opacity {
                    Anim {}
                }
            }

            TapHandler {
                margin: arrowContainer.hitMargin
                cursorShape: Qt.PointingHandCursor
                onTapped: root.toggleOverflow()
            }

            TapHandler {
                acceptedButtons: Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onTapped: root.openIcons()
            }

            MaterialIcon {
                id: arrowIcon

                anchors.centerIn: parent
                text: "expand_less"
                fontStyle: Tokens.font.icon.large
                rotation: {
                    if (root.inlineMode) {
                        if (root.isHorizontal)
                            return root.expanded ? 90 : 270;
                        return root.expanded ? 180 : 0;
                    }
                    return Config.bar.position === "top" ? 180 : Config.bar.position === "left" ? 90 : Config.bar.position === "right" ? 270 : 0;
                }

                Behavior on rotation {
                    Anim {}
                }
            }
        }
    }

    StyledRect {
        id: surface

        readonly property bool filled: root.hasBackground && widgetItems.count > 0
        readonly property real availableWidth: Math.max(0, root.width - root.arrowInset - root.arrowSize - root.arrowGap)

        x: root.isHorizontal ? (root.inlineMode ? Math.max(0, availableWidth - width) : root.arrowInset + root.arrowSize + root.arrowGap) : 0
        y: root.isHorizontal ? 0 : (root.inlineMode ? 0 : root.arrowInset + root.arrowSize + root.arrowGap)
        width: root.isHorizontal ? (root.inlineMode ? Math.round(availableWidth * layout.reveal) : availableWidth) : root.width
        height: root.isHorizontal ? root.height : Math.max(0, root.height - root.arrowInset - root.arrowSize - root.arrowGap)
        clip: true

        color: Qt.alpha(Colours.tPalette.m3surfaceContainer, surface.filled ? Config.bar.widgetBackgroundOpacity : 0)
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (!root.popouts)
                    return;
                root.openIcons();
                mouse.accepted = true;
            }
        }

        GridLayout {
            id: layout

            property real reveal: root.inlineMode && !root.expanded ? 0 : 1

            anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
            anchors.horizontalCenter: root.isHorizontal ? undefined : parent.horizontalCenter
            x: root.isHorizontal ? (root.inlineMode ? root.padding : Math.round((parent.width - width) / 2)) : 0

            columns: root.isHorizontal ? -1 : 1
            rows: root.isHorizontal ? 1 : -1
            flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
            columnSpacing: Tokens.spacing.small
            rowSpacing: Tokens.spacing.small

            NumberAnimation {
                id: layoutSlide

                target: layout
                property: "reveal"
                to: 1
                duration: Tokens.anim.durations.normal
                easing: Tokens.anim.standard

                onFinished: {
                    if (root.inlineClosing) {
                        root.inlineClosing = false;
                    }
                }
            }

            Repeater {
                id: widgetItems

                model: root.inlineExtraEntries
                delegate: root.widgetDelegate
            }
        }
    }

    StyledRect {
        id: dropMarker

        readonly property bool active: TrayDrag.active && root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y)
        readonly property var slot: dropMarker.active ? root.dropTarget(TrayDrag.kind === "icon" ? TrayDrag.key : TrayDrag.widgetId, TrayDrag.pos.x, TrayDrag.pos.y) : null

        visible: root.isHorizontal && dropMarker.active
        width: Tokens.padding.extraSmall
        height: Math.round(root.barThickness * 0.6)
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        color: Colours.palette.m3primary
        x: dropMarker.slot ? Math.round(dropMarker.slot.mapToItem(root, 0, 0).x - root.spacing / 2 - width / 2) : Math.round(surface.x + surface.width / 2 - width / 2)
        y: Math.round((root.height - height) / 2)
    }
}
