pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.bar

Item {
    id: root

    readonly property alias layout: trayGroup
    readonly property alias expandIcon: trayGroup.expandBtn

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness
    readonly property int spacing: Tokens.spacing.extraSmall
    readonly property bool hasBackground: Config.bar.tray.background
    readonly property bool inlineMode: Config.bar.tray.compact && Config.bar.tray.style === "inline"

    // Pinned apps are the ones the tray has been told to keep visible. They share the
    // capsule with the button that opens the rest of the tray, instead of sitting in a
    // second capsule of their own.
    readonly property var pinnedItems: root.showTrayIcons ? TrayRegistry.visibleItems : []
    readonly property int pinnedCount: root.pinnedItems.length
    readonly property bool hasPinned: root.pinnedCount > 0

    readonly property var inlineExtraEntries: {
        if (Config.bar.tray.compact && (!root.inlineMode || !root.expanded))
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

    property var bar: null
    property var popouts
    property var widgetDelegate: null
    property bool showTrayIcons: true
    property string zone: "right"
    property bool expanded: false

    readonly property bool hasOverflow: (root.showTrayIcons && TrayRegistry.overflowCount > 0) || BarWidgets.overflowWidgets(GlobalConfig.bar).length > 0
    readonly property bool showArrow: Config.bar.tray.compact && root.hasOverflow
    readonly property bool trayOpen: Boolean((root.popouts && root.popouts.hasCurrent && root.popouts.currentName === "trayOverflow") || (root.inlineMode && root.expanded))
    readonly property bool unpinnedSegmentVisible: root.inlineExtraEntries.length > 0
    readonly property bool pinnedSegmentVisible: root.hasPinned
    readonly property bool kbSegmentVisible: root.showTrayIcons && BarWidgets.trayAbsorbsKbLayout() && (Kwin.kbLayout || "").length > 0
    readonly property bool hasSegments: root.unpinnedSegmentVisible || root.pinnedSegmentVisible || root.kbSegmentVisible
    readonly property bool hasContent: root.showArrow || root.hasSegments
    readonly property bool filled: root.hasBackground && root.hasSegments

    readonly property real buttonSize: Math.max(22, root.barThickness - Tokens.padding.extraSmall * 2)
    readonly property int padding: root.hasContent ? Tokens.padding.extraSmall : 0
    readonly property real splitGap: Math.floor(Tokens.spacing.extraSmall / 2)
    readonly property color segmentColour: Qt.alpha(Colours.tPalette.m3surfaceContainer, root.filled ? Config.bar.widgetBackgroundOpacity : 0)

    readonly property real nonAnimHeight: {
        if (root.isHorizontal)
            return root.barThickness;
        if (!root.hasContent)
            return 0;
        return trayGroup.implicitHeight;
    }
    readonly property real nonAnimWidth: {
        if (!root.isHorizontal)
            return root.barThickness;
        if (!root.hasContent)
            return 0;
        return trayGroup.implicitWidth;
    }

    function ownPoint(x: real, y: real): point {
        return TrayDrag.toLocal(root.Window.window, x, y);
    }

    function layoutPoint(x: real, y: real): point {
        const own = root.ownPoint(x, y);
        return trayGroup.mapFromItem(null, own.x, own.y);
    }

    function childId(child: var): string {
        if (!child)
            return "";
        if (typeof child.key === "string" && child.key.length > 0)
            return TrayRegistry.rowOf(child.key);
        if (typeof child.entryId === "string" && child.entryId.length > 0)
            return child.entryId;
        if (typeof child.id === "string")
            return child.id;
        if (typeof child.widgetId === "string")
            return child.widgetId;
        return "";
    }

    function findDropTarget(repeaters: var, id: string, x: real, y: real): var {
        const p = root.layoutPoint(x, y);
        const along = root.isHorizontal ? p.x : p.y;
        let best = null;
        let bestDist = Infinity;
        for (const repeater of repeaters) {
            for (let i = 0; i < repeater.count; i++) {
                const child = repeater.itemAt(i);
                if (!child || !child.visible)
                    continue;
                if (root.childId(child) === id)
                    continue;
                const origin = child.mapToItem(trayGroup, 0, 0);
                const start = root.isHorizontal ? origin.x : origin.y;
                const size = root.isHorizontal ? child.width : child.height;
                if (size <= 0)
                    continue;
                const dist = Math.abs(along - (start + size / 2));
                if (dist < bestDist) {
                    bestDist = dist;
                    best = child;
                }
            }
        }
        return best;
    }

    function dropTarget(id: string, x: real, y: real): var {
        return root.findDropTarget([widgetItems], id, x, y);
    }

    function pinnedChild(key: string): var {
        for (let i = 0; i < pinnedRepeater.count; i++) {
            const child = pinnedRepeater.itemAt(i);
            if (child && child.key === key)
                return child;
        }
        return null;
    }

    // The slot a drop takes among the pinned apps, ignoring the icon being carried. The
    // pinned list and the dock's list answer a drop the same way: past a centre means the
    // next place, before it means the one it is over.
    function pinnedDrop(x: real, y: real): var {
        const p = root.layoutPoint(x, y);
        const along = root.isHorizontal ? p.x : p.y;
        const carried = TrayDrag.kind === "icon" ? TrayDrag.key : "";
        const children = [];
        for (let i = 0; i < pinnedRepeater.count; i++) {
            const child = pinnedRepeater.itemAt(i);
            if (!child || !child.visible || !child.key || child.key === carried)
                continue;
            const origin = child.mapToItem(trayGroup, 0, 0);
            const start = root.isHorizontal ? origin.x : origin.y;
            const size = root.isHorizontal ? child.width : child.height;
            children.push({
                key: child.key,
                center: start + size / 2
            });
        }
        if (children.length === 0)
            return {
                key: "",
                after: true
            };
        for (let i = 0; i < children.length; i++) {
            if (along < children[i].center)
                return {
                    key: children[i].key,
                    after: false
                };
        }
        return {
            key: children[children.length - 1].key,
            after: true
        };
    }

    function widgetAt(barItem: var, x: real, y: real): var {
        const p = trayGroup.mapFromItem(barItem, x, y);
        for (let i = 0; i < widgetItems.count; i++) {
            const child = widgetItems.itemAt(i);
            if (!child || !child.visible)
                continue;
            const origin = child.mapToItem(trayGroup, 0, 0);
            if (p.x >= origin.x && p.x <= origin.x + child.width && p.y >= origin.y && p.y <= origin.y + child.height)
                return child;
        }
        return null;
    }

    function arrowHit(barItem: var, pos: real): bool {
        const item = trayGroup.expandBtn;
        if (!item || !item.visible)
            return false;
        const center = root.isHorizontal ? item.mapToItem(barItem, item.width / 2, 0).x : item.mapToItem(barItem, 0, item.height / 2).y;
        const size = root.isHorizontal ? item.width : item.height;
        return pos >= center - size / 2 - root.spacing && pos <= center + size / 2 + root.spacing;
    }

    function anchor(): real {
        const item = trayGroup.expandBtn;
        if (item) {
            return root.isHorizontal
                ? item.mapToItem(null, item.width / 2, 0).x
                : item.mapToItem(null, 0, item.height / 2).y;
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

    function openIcons(): void {
        if (!root.popouts)
            return;
        root.popouts.currentName = "trayicons";
        root.popouts.currentCenter = root.isHorizontal ? root.mapToItem(null, root.implicitWidth / 2, 0).x : (root.mapToItem(null, 0, root.implicitHeight / 2).y ?? 0);
        root.popouts.hasCurrent = true;
    }

    function openKeyboardLayout(button: Item): void {
        if (!root.popouts)
            return;
        if (root.popouts.hasCurrent && root.popouts.currentName === "kblayout") {
            root.popouts.hasCurrent = false;
            return;
        }
        root.popouts.sourcePanel = "bar";
        root.popouts.currentName = "kblayout";
        root.popouts.currentCenter = root.isHorizontal ? button.mapToItem(null, button.width / 2, 0).x : button.mapToItem(null, 0, button.height / 2).y;
        root.popouts.hasCurrent = true;
        root.popouts.staysOpen = true;
    }

    function openStatusIconsContext(button: Item): void {
        if (!root.popouts)
            return;
        root.popouts.sourcePanel = "bar";
        root.popouts.currentName = "statusiconscontext";
        root.popouts.currentCenter = root.isHorizontal ? button.mapToItem(null, button.width / 2, 0).x : button.mapToItem(null, 0, button.height / 2).y;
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
    function livePinnedReorder(): void {
        if (!TrayDrag.active || TrayDrag.kind !== "icon")
            return;
        if (TrayRegistry.stateOf(TrayDrag.key) !== "visible")
            return;
        if (!root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y))
            return;
        const info = root.pinnedDrop(TrayDrag.pos.x, TrayDrag.pos.y);
        if (info.key.length > 0)
            TrayRegistry.moveKey(TrayDrag.key, info.key, info.after);
    }

    function trayDrop(source: var, x: real, y: real): void {
        if (!source)
            return;

        if (source.kind === "icon") {
            const info = root.pinnedDrop(x, y);
            BarPlacements.pinTray(source.key, info.key, info.after);
            if (root.inlineMode)
                root.expanded = true;
            return;
        }

        const target = root.findDropTarget([widgetItems], source.widgetId, x, y);
        const id = source.widgetId;
        const beforeId = target ? root.childId(target) : "";
        const isTrayRow = TrayRegistry.keyOfRow(id).length > 0;
        BarPlacements.setPlacement(id, isTrayRow ? BarPlacements.trayZone : "bar", {
            zone: isTrayRow ? undefined : root.zone,
            beforeId: beforeId,
            beforeKey: TrayRegistry.keyOfRow(beforeId),
            inStatusPill: false
        });
        if (root.inlineMode)
            root.expanded = true;
    }

    visible: implicitWidth > 0 && implicitHeight > 0

    implicitWidth: isHorizontal ? nonAnimWidth : barThickness
    implicitHeight: isHorizontal ? barThickness : nonAnimHeight

    onWidthChanged: root.followBox()
    onHeightChanged: root.followBox()
    onXChanged: root.followBox()
    onYChanged: root.followBox()
    onInlineModeChanged: {
        if (!root.inlineMode)
            root.expanded = false;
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

        function onPosChanged(): void {
            root.livePinnedReorder();
        }

        target: TrayDrag
    }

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

    SplitButton {
        id: trayGroup

        anchors.centerIn: parent
        visible: root.hasContent
        expandFirst: false
        vertical: !root.isHorizontal
        showLeft: root.hasSegments
        showExpand: root.showArrow
        leftInteractive: false
        customExpand: true
        expandOpen: root.trayOpen
        expandButtons: Qt.LeftButton | Qt.RightButton
        expandHover: false
        centerExpandIcon: true
        expandIconAngle: {
            if (root.inlineMode) {
                if (root.isHorizontal)
                    return root.expanded ? 270 : 90;
                return root.expanded ? 0 : 180;
            }
            const base = Config.bar.position === "top" ? 0 : Config.bar.position === "left" ? 270 : Config.bar.position === "right" ? 90 : 180;
            return root.trayOpen ? (base + 180) % 360 : base;
        }
        buttonHeight: root.barThickness
        horizontalPadding: 0
        colour: root.segmentColour
        leftColour: "transparent"
        expandColour: root.segmentColour
        textColour: Colours.palette.m3onSurface

        onExpandClicked: button => {
            if (button === Qt.RightButton)
                root.openIcons();
            else
                root.toggleOverflow();
        }

        GridLayout {
            id: trayLayout

            width: implicitWidth
            height: implicitHeight
            columns: root.isHorizontal ? -1 : 1
            rows: root.isHorizontal ? 1 : -1
            flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
            columnSpacing: root.splitGap
            rowSpacing: root.splitGap

            StyledRect {
                id: keyboardSegment

                readonly property bool beforeInner: false
                readonly property bool afterInner: root.unpinnedSegmentVisible || root.pinnedSegmentVisible || root.showArrow
                readonly property real beforeRadius: beforeInner ? trayGroup.innerRadius : trayGroup.outerRadius
                readonly property real afterRadius: afterInner ? trayGroup.innerRadius : trayGroup.outerRadius
                readonly property font kbLayoutFont: Tokens.font.mono.builders.small.scale(0.8).build()
                readonly property real kbSidePadding: root.padding + Tokens.padding.extraSmall / 2

                visible: root.kbSegmentVisible
                color: root.segmentColour
                radius: trayGroup.outerRadius
                topLeftRadius: beforeRadius
                bottomLeftRadius: root.isHorizontal ? beforeRadius : afterRadius
                topRightRadius: root.isHorizontal ? afterRadius : beforeRadius
                bottomRightRadius: afterRadius
                implicitWidth: root.isHorizontal ? Math.max(root.barThickness, kbLayoutMetrics.advanceWidth + kbSidePadding * 2) : root.barThickness
                implicitHeight: root.isHorizontal ? root.barThickness : Math.max(root.barThickness, kbLayoutMetrics.height + kbSidePadding * 2)

                TextMetrics {
                    id: kbLayoutMetrics

                    font: keyboardSegment.kbLayoutFont
                    text: "WWW"
                }

                StyledText {
                    id: kbLayoutLabel

                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: root.isHorizontal && keyboardSegment.afterInner ? Math.round((trayGroup.outerRadius - trayGroup.innerRadius) / 12) : 0
                    anchors.verticalCenterOffset: Math.round(Tokens.padding.extraSmall / 4)
                    width: keyboardSegment.width - keyboardSegment.kbSidePadding * 2
                    text: Kwin.kbLayout
                    color: Colours.palette.m3onSurface
                    font: keyboardSegment.kbLayoutFont
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                StateLayer {
                    anchors.fill: parent
                    rect.topLeftRadius: keyboardSegment.topLeftRadius
                    rect.topRightRadius: keyboardSegment.topRightRadius
                    rect.bottomLeftRadius: keyboardSegment.bottomLeftRadius
                    rect.bottomRightRadius: keyboardSegment.bottomRightRadius
                    color: Colours.palette.m3onSurface
                    showHoverBackground: false
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            root.openStatusIconsContext(keyboardSegment);
                        else
                            root.openKeyboardLayout(keyboardSegment);
                    }
                }
            }

            StyledRect {
                id: unpinnedSegment

                readonly property bool beforeInner: root.kbSegmentVisible
                readonly property bool afterInner: root.pinnedSegmentVisible || root.showArrow
                readonly property real beforeRadius: beforeInner ? trayGroup.innerRadius : trayGroup.outerRadius
                readonly property real afterRadius: afterInner ? trayGroup.innerRadius : trayGroup.outerRadius

                visible: root.unpinnedSegmentVisible
                color: root.segmentColour
                radius: trayGroup.outerRadius
                topLeftRadius: beforeRadius
                bottomLeftRadius: root.isHorizontal ? beforeRadius : afterRadius
                topRightRadius: root.isHorizontal ? afterRadius : beforeRadius
                bottomRightRadius: afterRadius
                implicitWidth: root.isHorizontal ? unpinnedLayout.implicitWidth + root.padding * 2 : root.barThickness
                implicitHeight: root.isHorizontal ? root.barThickness : unpinnedLayout.implicitHeight + root.padding * 2

                GridLayout {
                    id: unpinnedLayout

                    anchors.centerIn: parent
                    columns: root.isHorizontal ? -1 : 1
                    rows: root.isHorizontal ? 1 : -1
                    flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
                    columnSpacing: root.spacing
                    rowSpacing: root.spacing

                    Repeater {
                        id: widgetItems

                        model: root.inlineExtraEntries

                        TrayInlineButton {
                            Layout.preferredWidth: root.buttonSize
                            Layout.preferredHeight: root.buttonSize
                            Layout.minimumWidth: root.buttonSize
                            Layout.minimumHeight: root.buttonSize
                            Layout.maximumWidth: root.buttonSize
                            Layout.maximumHeight: root.buttonSize
                            buttonSize: root.buttonSize
                            delegateComponent: root.widgetDelegate
                            bar: root.bar
                            popouts: root.popouts
                        }
                    }
                }
            }


            StyledRect {
                id: pinnedSegment

                readonly property bool beforeInner: root.kbSegmentVisible || root.unpinnedSegmentVisible
                readonly property bool afterInner: root.showArrow
                readonly property real beforeRadius: beforeInner ? trayGroup.innerRadius : trayGroup.outerRadius
                readonly property real afterRadius: afterInner ? trayGroup.innerRadius : trayGroup.outerRadius

                visible: root.pinnedSegmentVisible
                color: root.segmentColour
                radius: trayGroup.outerRadius
                topLeftRadius: beforeRadius
                bottomLeftRadius: root.isHorizontal ? beforeRadius : afterRadius
                topRightRadius: root.isHorizontal ? afterRadius : beforeRadius
                bottomRightRadius: afterRadius
                implicitWidth: root.isHorizontal ? pinnedLayout.implicitWidth + root.padding * 2 : root.barThickness
                implicitHeight: root.isHorizontal ? root.barThickness : pinnedLayout.implicitHeight + root.padding * 2

                GridLayout {
                    id: pinnedLayout

                    anchors.centerIn: parent
                    columns: root.isHorizontal ? -1 : 1
                    rows: root.isHorizontal ? 1 : -1
                    flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
                    columnSpacing: root.spacing
                    rowSpacing: root.spacing

                    Repeater {
                        id: pinnedRepeater

                        model: ScriptModel {
                            values: root.pinnedItems
                        }

                        TrayItem {
                            Layout.alignment: root.isHorizontal ? Qt.AlignVCenter : Qt.AlignHCenter
                            Layout.preferredWidth: root.buttonSize
                            Layout.preferredHeight: root.buttonSize
                            Layout.minimumWidth: root.buttonSize
                            Layout.minimumHeight: root.buttonSize
                            Layout.maximumWidth: root.buttonSize
                            Layout.maximumHeight: root.buttonSize
                            popouts: root.popouts
                            draggable: true
                            capsuleHover: true
                            hoverSize: root.buttonSize
                        }
                    }
                }
            }
        }
    }

    Binding {
        target: root.widgetDelegate
        property: "ownHover"
        value: false
        when: root.widgetDelegate !== null
    }

    StyledRect {
        id: dropMarker

        readonly property bool active: TrayDrag.active && root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y)
        readonly property var info: dropMarker.active && TrayDrag.kind === "icon" ? root.pinnedDrop(TrayDrag.pos.x, TrayDrag.pos.y) : null
        readonly property var slot: {
            if (!dropMarker.active)
                return null;
            if (TrayDrag.kind === "icon")
                return dropMarker.info && dropMarker.info.key.length > 0 ? root.pinnedChild(dropMarker.info.key) : null;
            return root.dropTarget(TrayDrag.widgetId, TrayDrag.pos.x, TrayDrag.pos.y);
        }
        readonly property bool after: dropMarker.info ? dropMarker.info.after : false

        visible: root.isHorizontal && dropMarker.active
        width: Tokens.padding.extraSmall
        height: Math.round(root.barThickness * 0.6)
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        color: Colours.palette.m3primary
        x: dropMarker.after && dropMarker.slot ? Math.round(dropMarker.slot.mapToItem(root, 0, 0).x + dropMarker.slot.width + root.spacing / 2 - width / 2) : dropMarker.slot ? Math.round(dropMarker.slot.mapToItem(root, 0, 0).x - root.spacing / 2 - width / 2) : Math.round(root.width / 2 - width / 2)
        y: Math.round((root.height - height) / 2)
    }
}
