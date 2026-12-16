pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.components.widgets
import qs.services
import qs.utils
import qs.modules.bar

Item {
    id: root

    required property var bar

    property real spacing: Tokens.spacing.extraSmall

    property real padding: Tokens.padding.extraSmall

    readonly property real buttonSize: Math.max(22, root.bar.thickness - Tokens.padding.extraSmall * 2)
    readonly property real configuredItemSize: Math.max(16, Math.min(root.buttonSize, Config.bar.dock.iconSize))
    readonly property real iconSize: Math.floor(root.configuredItemSize * 0.85 / 2) * 2
    readonly property bool launcherShown: Config.bar.dock.showLauncher
    readonly property bool hasApps: DockManager.dock(root.screenName, "bar").count > 0
    readonly property real segmentGap: Math.floor(Tokens.spacing.extraSmall / 2)
    readonly property real outerRadius: root.bar.thickness / 2 * Math.min(1, Tokens.rounding.scale)
    readonly property real innerRadius: Tokens.rounding.medium / 2
    readonly property real launcherAdvance: root.launcherShown ? root.bar.thickness + (root.hasApps ? root.segmentGap : 0) : 0
    readonly property color segmentColour: Qt.alpha(Colours.tPalette.m3surfaceContainer, Config.bar.dock.background ? Config.bar.widgetBackgroundOpacity : 0)
    readonly property bool contextMenuOpen: Boolean(bar.popouts && bar.popouts.hasCurrent && (bar.popouts.currentName === "dockcontext" || bar.popouts.currentName === "dockbgcontext" || bar.popouts.currentName === "osiconcontext"))
    readonly property string screenName: (root.bar && root.bar.screen) ? root.bar.screen.name : ""

    function schedulePublishMinimizeGeometry(): void {
        if (!root.visible || !DockManager._shown("bar"))
            return;
        Qt.callLater(root.publishMinimizeGeometry);
    }

    function publishMinimizeGeometry(): void {
        const win = QsWindow.window;
        if (!win || listView.width <= 0 || listView.height <= 0)
            return;

        const origin = listView.mapToItem(null, 0, 0);
        DockManager.publishMinimizeGeometries(
            root.screenName,
            root,
            win,
            bar.isHorizontal,
            origin.x,
            origin.y,
            container.itemSize,
            root.spacing,
            bar.isHorizontal ? listView.width : listView.height,
            bar.isHorizontal ? listView.contentX : listView.contentY,
            Config.bar.position,
            "bar"
        );
    }

    function handleWheel(angleDelta: point): void {
        scrollByWheel(angleDelta, Qt.point(0, 0));
    }

    function scrollByWheel(angleDelta: point, pixelDelta: point): void {
        if (DockManager.reordering) return;

        const isH = bar.isHorizontal;
        const fullSpan = Math.max(isH ? listView.contentWidth : listView.contentHeight, container.__computedContentWidth);
        const viewSpan = isH ? listView.width : listView.height;
        const maxScroll = Math.max(0, fullSpan - viewSpan);
        if (maxScroll <= 0) return;

        const rawDelta = isH
            ? (Math.abs(angleDelta.x) > Math.abs(angleDelta.y) ? angleDelta.x : angleDelta.y)
            : (Math.abs(angleDelta.y) > Math.abs(angleDelta.x) ? angleDelta.y : angleDelta.x);

        const rawPixel = isH
            ? (Math.abs(pixelDelta.x) > Math.abs(pixelDelta.y) ? pixelDelta.x : pixelDelta.y)
            : (Math.abs(pixelDelta.y) > Math.abs(pixelDelta.x) ? pixelDelta.y : pixelDelta.x);

        if (rawPixel !== 0) {
            scrollAnim.stop();
            const current = isH ? listView.contentX : listView.contentY;
            const target = Math.max(0, Math.min(maxScroll, current - rawPixel));
            if (isH) listView.contentX = target;
            else listView.contentY = target;
            root.publishMinimizeGeometry();
            return;
        }

        if (rawDelta === 0) return;

        const step = container.itemSize + root.spacing;
        const scrollAmount = -(rawDelta / 120) * step;

        const current = scrollAnim.running ? scrollAnim.to : (isH ? listView.contentX : listView.contentY);
        const target = Math.max(0, Math.min(maxScroll, current + scrollAmount));

        scrollAnim.stop();
        scrollAnim.from = isH ? listView.contentX : listView.contentY;
        scrollAnim.to = target;
        scrollAnim.start();
    }

    function clampScroll(): void {
        const isH = bar.isHorizontal;
        const fullSpan = Math.max(isH ? listView.contentWidth : listView.contentHeight, container.__computedContentWidth);
        const viewSpan = isH ? listView.width : listView.height;
        const maxScroll = Math.max(0, fullSpan - viewSpan);
        if (isH) {
            if (listView.contentX > maxScroll)
                listView.contentX = maxScroll;
        } else {
            if (listView.contentY > maxScroll)
                listView.contentY = maxScroll;
        }
    }

    function handleHover(relPos: real, isHorizontal: bool): void {
        if (root.contextMenuOpen) return;

        const itemSize = container.itemSize;
        const adjustedPos = isHorizontal ? relPos - container.x - padding : relPos - container.y - padding;
        const visibleSpan = isHorizontal ? listView.width : listView.height;

        if (adjustedPos < -itemSize || adjustedPos > visibleSpan + itemSize) {
            bar.popouts.hasCurrent = false;
            return;
        }

        // Which item is hovered comes from the item itself; working an index out here
        // needed the header slot and drifted, closing the preview of the icons at the ends.
    }

    implicitWidth: dockGroup.implicitWidth
    implicitHeight: dockGroup.implicitHeight

    onVisibleChanged: root.schedulePublishMinimizeGeometry()
    onXChanged: root.schedulePublishMinimizeGeometry()
    onYChanged: root.schedulePublishMinimizeGeometry()
    onSpacingChanged: root.schedulePublishMinimizeGeometry()
    onLauncherAdvanceChanged: root.schedulePublishMinimizeGeometry()

    Component.onCompleted: {
        if (root.bar && root.bar.screen)
            Visibilities.registerDock(root.bar.screen, root);
        root.schedulePublishMinimizeGeometry();
    }

    Component.onDestruction: {
        if (root.bar && root.bar.screen)
            Visibilities.unregisterDock(root.bar.screen);
    }

    Item {
        id: hoverArea

        readonly property real crossMargin: bar.isHorizontal
            ? Math.max(0, (bar.height - root.height) / 2)
            : Math.max(0, (bar.width - root.width) / 2)

        z: 1000
        x: bar.isHorizontal ? 0 : -crossMargin
        y: bar.isHorizontal ? -crossMargin : 0
        width: bar.isHorizontal ? root.width : Math.max(root.width, bar.width)
        height: bar.isHorizontal ? Math.max(root.height, bar.height) : root.height

        HoverHandler {
            id: dockHover

            enabled: !root.contextMenuOpen
        }
    }

    Connections {
        function onMinimizeGeometriesDirty(screen: string, source: string): void {
            if ((!screen || screen === root.screenName) && (!source || source === "bar"))
                root.schedulePublishMinimizeGeometry();
        }

        target: DockManager
    }

    Connections {
        function onPositionChanged(): void {
            root.schedulePublishMinimizeGeometry();
        }

        target: Config.bar
    }

    Connections {
        function onIsHorizontalChanged(): void {
            scrollAnim.stop();
        }

        target: bar
    }

    SplitButton {
        id: dockGroup

        anchors.centerIn: parent
        visible: root.launcherShown || root.hasApps
        expandFirst: true
        vertical: !root.bar.isHorizontal
        showLeft: root.hasApps
        showExpand: root.launcherShown
        leftInteractive: false
        customExpand: true
        expandButtons: Qt.LeftButton | Qt.RightButton
        expandHover: false
        buttonHeight: root.bar.thickness
        horizontalPadding: 0
        colour: root.segmentColour
        leftColour: "transparent"
        expandColour: root.segmentColour
        textColour: Colours.palette.m3onSurface
        spacing: root.segmentGap

        expandContent: Component {
            Item {
                implicitWidth: root.iconSize
                implicitHeight: root.iconSize

                OsIcon {
                    anchors.centerIn: parent
                    bar: root.bar
                    iconSize: root.iconSize
                    interactive: false
                }

                HoverHandler {
                    enabled: !root.contextMenuOpen
                    onHoveredChanged: {
                        if (hovered && root.bar.popouts.currentName === "dockhover")
                            root.bar.popouts.hasCurrent = false;
                    }
                }
            }
        }

        onExpandClicked: button => {
            if (button === Qt.RightButton) {
                const popouts = root.bar.popouts;
                if (!popouts)
                    return;
                if (popouts.hasCurrent && popouts.currentName === "osiconcontext") {
                    popouts.hasCurrent = false;
                } else {
                    popouts.sourcePanel = "bar";
                    popouts.currentName = "osiconcontext";
                    popouts.currentCenter = root.bar.isHorizontal ? dockGroup.expandBtn.mapToItem(null, dockGroup.expandBtn.width / 2, 0).x : (dockGroup.expandBtn.mapToItem(null, 0, dockGroup.expandBtn.height / 2).y ?? 0);
                    popouts.hasCurrent = true;
                }
                return;
            }
            Visibilities.toggleLauncher("");
        }

    StyledRect {
        id: container

        property int __itemCount: DockManager.dock(root.screenName, "bar").count
        property real itemSize: root.buttonSize
        property real __computedContentWidth: {
            if (__itemCount <= 0)
                return 0;
            const listSpan = listView ? (bar.isHorizontal ? listView.contentWidth : listView.contentHeight) : 0;
            if (listSpan > 0)
                return listSpan;
            return __itemCount * itemSize + (__itemCount - 1) * root.spacing;
        }

        property string currentZone: {
            const zone = bar.zones.find(z => z.entries.some(e => e.id === "dock"));
            return zone ? zone.zone : "middle";
        }

        property real availableSize: {
            if (!bar) return 9999;

            const W = bar.isHorizontal ? bar.width : bar.height;
            const spacing = Tokens.spacing.medium;
            const pad = bar.vPadding;

            let otherSize = 0;
            if (root.parent && root.parent.parent) {
                const layout = root.parent.parent;
                for (let i = 0; i < layout.children.length; i++) {
                    const child = layout.children[i];
                    if (child !== root.parent && child.visible) {
                        otherSize += (bar.isHorizontal ? child.implicitWidth : child.implicitHeight) + spacing;
                    }
                }
            }

            let result = 0;
            if (currentZone === "left") {
                const M = bar.middleZoneSize;
                const R = bar.rightZoneSize;
                let maxZone = W - 2*pad;
                if (M > 0) maxZone = W / 2 - M / 2 - spacing - pad;
                else if (R > 0) maxZone = W - R - spacing - 2*pad;

                result = Math.max(0, maxZone - otherSize);
            } else if (currentZone === "right") {
                const L = bar.leftZoneSize;
                const M = bar.middleZoneSize;
                let maxZone = W - 2*pad;
                if (M > 0) maxZone = W / 2 - M / 2 - spacing - pad;
                else if (L > 0) maxZone = W - L - spacing - 2*pad;

                result = Math.max(0, maxZone - otherSize);
            } else {
                const L = bar.leftZoneSize;
                const R = bar.rightZoneSize;
                let maxZone = W - 2*pad;
                if (L > 0) maxZone -= (L + spacing);
                if (R > 0) maxZone -= (R + spacing);

                result = Math.max(0, maxZone - otherSize);
            }

            return result;
        }

        property real availableForApps: Math.max(0, availableSize - root.launcherAdvance)
        property int maxHorizontalItems: Math.max(0, Math.floor((availableForApps - padding * 2 - itemSize * 0.5) / (itemSize + spacing)))
        property real maxHorizontalSize: maxHorizontalItems >= 1 ? ((maxHorizontalItems + 0.5) * itemSize + maxHorizontalItems * spacing + padding * 2) : availableForApps
        property int maxVerticalItems: Math.max(0, Math.floor((availableForApps - padding * 2 - itemSize * 0.5) / (itemSize + spacing)))
        property real maxVerticalSize: maxVerticalItems >= 1 ? ((maxVerticalItems + 0.5) * itemSize + maxVerticalItems * spacing + padding * 2) : availableForApps

        visible: __itemCount > 0
        color: root.segmentColour
        radius: root.outerRadius
        topLeftRadius: root.launcherShown ? root.innerRadius : root.outerRadius
        bottomLeftRadius: bar.isHorizontal ? (root.launcherShown ? root.innerRadius : root.outerRadius) : root.outerRadius
        topRightRadius: bar.isHorizontal ? root.outerRadius : (root.launcherShown ? root.innerRadius : root.outerRadius)
        bottomRightRadius: root.outerRadius
        implicitWidth: bar.isHorizontal ? (__computedContentWidth + padding * 2) : bar.thickness
        implicitHeight: bar.isHorizontal ? bar.thickness : (__computedContentWidth + padding * 2)
        width: bar.isHorizontal ? Math.min(implicitWidth, Config.bar.dock.labelMode !== "none" ? availableForApps : maxHorizontalSize) : implicitWidth
        height: !bar.isHorizontal ? Math.min(implicitHeight, maxVerticalSize) : implicitHeight

        onXChanged: root.schedulePublishMinimizeGeometry()
        onYChanged: root.schedulePublishMinimizeGeometry()
        onItemSizeChanged: root.schedulePublishMinimizeGeometry()

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            enabled: container.__itemCount > 0

            onClicked: mouse => {
                const popouts = root.bar?.popouts;
                if (!popouts)
                    return;
                popouts.sourcePanel = "bar";
                popouts.currentName = "dockbgcontext";
                popouts.currentCenter = bar.isHorizontal ? container.mapToItem(null, container.width / 2, 0).x : (container.mapToItem(null, 0, container.height / 2).y ?? 0);
                popouts.hasCurrent = true;
                mouse.accepted = true;
            }
        }

        Item {
            id: layout

            anchors.fill: parent

            WheelHandler {
                id: wheelHandler

                target: null
                orientation: Qt.Vertical | Qt.Horizontal

                onWheel: event => {
                    root.scrollByWheel(event.angleDelta, event.pixelDelta);
                }
            }

            NumberAnimation {
                id: scrollAnim

                target: listView
                property: bar.isHorizontal ? "contentX" : "contentY"
                duration: Tokens.anim.durations.expressiveFastSpatial
                easing: Tokens.anim.expressiveFastSpatial

                onRunningChanged: {
                    if (!running) {
                        root.publishMinimizeGeometry();
                    }
                }
            }

            Item {
                id: listClip

                readonly property real crossMargin: Math.ceil(container.itemSize * Math.max(1, Config.bar.dock.maxMagnification))

                x: bar.isHorizontal ? root.padding : (Config.bar.position === "left" ? 0 : container.width - width)
                y: bar.isHorizontal ? (Config.bar.position === "top" ? 0 : container.height - height) : root.padding
                width: bar.isHorizontal ? (container.width - root.padding * 2) : (container.width + crossMargin)
                height: bar.isHorizontal ? (container.height + crossMargin) : (container.height - root.padding * 2)
                clip: listView.interactive

                ListView {
                    id: listView

                    x: bar.isHorizontal ? 0 : (Config.bar.position === "left" ? Math.round((container.width - container.itemSize) / 2) : listClip.width - container.width + Math.round((container.width - container.itemSize) / 2))
                    y: bar.isHorizontal ? (Config.bar.position === "top" ? Math.round((container.height - container.itemSize) / 2) : listClip.height - container.height + Math.round((container.height - container.itemSize) / 2)) : 0
                    width: bar.isHorizontal ? listClip.width : container.itemSize
                    height: bar.isHorizontal ? container.itemSize : listClip.height
                    orientation: bar.isHorizontal ? ListView.Horizontal : ListView.Vertical
                    spacing: root.spacing
                    interactive: bar.isHorizontal ? contentWidth > width + 1 : contentHeight > height + 1
                    clip: false

                    onXChanged: root.schedulePublishMinimizeGeometry()
                    onYChanged: root.schedulePublishMinimizeGeometry()
                    onContentXChanged: root.schedulePublishMinimizeGeometry()
                    onContentYChanged: root.schedulePublishMinimizeGeometry()
                    onContentWidthChanged: {
                        root.clampScroll();
                        root.schedulePublishMinimizeGeometry();
                    }
                    onWidthChanged: {
                        root.clampScroll();
                        root.schedulePublishMinimizeGeometry();
                    }
                    onContentHeightChanged: {
                        root.clampScroll();
                        root.schedulePublishMinimizeGeometry();
                    }
                    onHeightChanged: {
                        root.clampScroll();
                        root.schedulePublishMinimizeGeometry();
                    }

                    add: Transition {
                        Anim { property: "scale"; from: 0.9; to: 1; type: Anim.FastSpatial }
                    }
                    remove: Transition {
                        Anim { property: "scale"; from: 1; to: 0.9; type: Anim.FastEffects }
                    }

                    move: Transition {
                        Anim { properties: "x,y"; type: Anim.FastSpatial }
                    }
                    moveDisplaced: Transition {
                        Anim { properties: "x,y"; type: Anim.FastSpatial }
                    }

                    model: DelegateModel {
                        id: visualModel

                        model: DockManager.dock(root.screenName, "bar").model
                        delegate: dockDelegate
                    }
                }

                StyledScrollBar {
                    flickable: listView
                    orientation: Qt.Horizontal
                    size: listView.visibleArea.widthRatio
                    position: listView.visibleArea.xPosition
                    shouldBeActive: dockHover.hovered || listView.moving || scrollAnim.running
                    anchors.left: listView.left
                    anchors.right: listView.right
                    anchors.bottom: listView.bottom
                    anchors.bottomMargin: -root.padding + 2
                    visible: bar.isHorizontal && listView.contentWidth > listView.width + 1
                }

                StyledScrollBar {
                    flickable: listView
                    orientation: Qt.Vertical
                    size: listView.visibleArea.heightRatio
                    position: listView.visibleArea.yPosition
                    shouldBeActive: dockHover.hovered || listView.moving || scrollAnim.running
                    anchors.top: listView.top
                    anchors.bottom: listView.bottom
                    anchors.right: listView.right
                    anchors.rightMargin: -root.padding + 2
                    visible: !bar.isHorizontal && listView.contentHeight > listView.height + 1
                }
            }
        }
        }
    }

        Component {
            id: dockDelegate

            DockItem {
                id: itemDelegate

                screenName: root.screenName

                itemSize: container.itemSize
                iconSize: root.iconSize
                maxMagnification: Config.bar.dock.magnification ? (Config.bar.dock.maxMagnification ?? 1.0) : 1.0
                recolourIcons: Config.bar.dock.recolourIcons
                showBadges: Config.bar.dock.showBadges
                indicatorStyle: Config.bar.dock.indicatorStyle
                launchingStyle: Config.bar.dock.launchingStyle ?? "circle"
                position: Config.bar.position
                isHorizontal: bar.isHorizontal
                sourcePanel: "bar"
                popouts: bar.popouts
                listView: listView
                labelMode: Config.bar.dock.labelMode
                fixedLabelWidth: Config.bar.dock.fixedLabelWidth
                labelWidth: Config.bar.dock.labelWidth
                maxLabelWidth: Config.bar.dock.maxLabelWidth
                labelSize: Config.bar.dock.labelSize
                isHovered: {
                    if (!dockHover.hovered || root.contextMenuOpen)
                        return false;
                    const crossPos = bar.isHorizontal ? dockHover.point.position.y : dockHover.point.position.x;
                    const crossMax = bar.isHorizontal ? hoverArea.height : hoverArea.width;
                    if (crossPos < 0 || crossPos > crossMax)
                        return false;
                    const p = hoverArea.mapToItem(container, dockHover.point.position.x, dockHover.point.position.y);
                    const cursorPos = bar.isHorizontal ? p.x : p.y;
                    const origin = itemDelegate.mapToItem(container, 0, 0);
                    const itemStart = bar.isHorizontal ? origin.x : origin.y;
                    const itemSpan = bar.isHorizontal ? itemDelegate.width : itemDelegate.height;
                    const halfGap = root.spacing / 2;
                    return cursorPos >= (itemStart - halfGap) && cursorPos < (itemStart + itemSpan + halfGap);
                }
                magnificationScale: {
                    if (!Config.bar.dock.magnification || !dockHover.hovered || root.contextMenuOpen)
                        return 1.0;
                    const crossPos = bar.isHorizontal ? dockHover.point.position.y : dockHover.point.position.x;
                    const crossMax = bar.isHorizontal ? hoverArea.height : hoverArea.width;
                    if (crossPos < 0 || crossPos > crossMax)
                        return 1.0;
                    const p = hoverArea.mapToItem(container, dockHover.point.position.x, dockHover.point.position.y);
                    const cursorPos = bar.isHorizontal ? p.x : p.y;
                    const origin = itemDelegate.mapToItem(container, 0, 0);
                    const itemStart = bar.isHorizontal ? origin.x : origin.y;
                    const itemSpan = bar.isHorizontal ? itemDelegate.width : itemDelegate.height;
                    const itemEnd = itemStart + itemSpan;
                    const dist = cursorPos < itemStart ? itemStart - cursorPos : cursorPos > itemEnd ? cursorPos - itemEnd : 0;
                    const reach = (container.itemSize + root.spacing) * 2.2;
                    if (dist >= reach)
                        return 1.0;
                    const factor = (1.0 + Math.cos((dist / reach) * Math.PI)) / 2.0;
                    return 1.0 + ((Config.bar.dock.maxMagnification ?? 1.0) - 1.0) * factor;
                }
            }
        }
    }
