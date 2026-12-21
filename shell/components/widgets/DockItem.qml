pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils

Item {
    id: root

    required property int index
    required property string appId
    property string screenName: ""
    property var tile: DockManager.tileFor(root.screenName, root.appId, root.sourcePanel)

    property real itemSize: 48
    property real iconSize: 32
    property bool recolourIcons: false
    property bool showBadges: true
    property bool activeIndicators: true
    property string indicatorStyle: "pill"
    readonly property real indicatorThickness: Math.max(2, Math.round(root.iconSize * 0.08 * root.currentScale))
    readonly property real dpr: (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1
    readonly property real maxMag: Math.max(1, root.maxMagnification)
    readonly property int iconMaxSize: Math.round(root.iconSize * root.maxMag)
    readonly property int iconCacheExtent: Math.round(root.iconMaxSize * root.dpr)
    property string position: "bottom"
    property bool isHorizontal: root.position === "top" || root.position === "bottom"
    property real magnificationScale: 1.0
    property real maxMagnification: 1.0
    property bool isHovered: false
    property string sourcePanel: "dockPanel"
    property var popouts: null
    property var listView: null

    property string launchingStyle: Config.dockPanel.launchingStyle ?? "circle"
    readonly property bool isLaunching: root.tile?.isLaunching ?? false

    property string labelMode: root.sourcePanel === "dockPanel" ? Config.dockPanel.labelMode : Config.bar.dock.labelMode
    property bool labelOpenedOnly: root.sourcePanel === "dockPanel" ? Config.dockPanel.labelOpenedOnly : Config.bar.dock.labelOpenedOnly
    readonly property bool previewOnHover: root.sourcePanel === "dockPanel" ? Config.dockPanel.previewOnHover : Config.bar.dock.previewOnHover
    property bool fixedLabelWidth: root.sourcePanel === "dockPanel" ? Config.dockPanel.fixedLabelWidth : Config.bar.dock.fixedLabelWidth
    property int labelWidth: root.sourcePanel === "dockPanel" ? Config.dockPanel.labelWidth : Config.bar.dock.labelWidth
    property int maxLabelWidth: root.sourcePanel === "dockPanel" ? Config.dockPanel.maxLabelWidth : Config.bar.dock.maxLabelWidth
    property int labelSize: root.sourcePanel === "dockPanel" ? Config.dockPanel.labelSize : Config.bar.dock.labelSize
    readonly property bool startupAnimEnabled: Tokens.anim.durations.expressiveDefaultSpatial > 0
    readonly property int startupStagger: Math.round(Tokens.anim.durations.expressiveFastEffects * 0.27)
    property bool animateOnLoad: false
    property real startupOffset: (root.animateOnLoad && root.startupAnimEnabled) ? Math.round(root.itemSize * 0.9) : 0
    property real startupOpacity: (root.animateOnLoad && root.startupAnimEnabled) ? 0 : 1

    readonly property string labelText: {
        if (!root.tile || root.labelMode === "none")
            return "";
        const tops = root.tile.toplevels ?? [];
        if (root.labelOpenedOnly && tops.length === 0)
            return "";
        if (root.labelMode === "title") {
            if (tops.length > 0) {
                for (let i = 0; i < tops.length; i++) {
                    if (tops[i].focused && tops[i].title)
                        return tops[i].title;
                }
                if (tops[0] && tops[0].title)
                    return tops[0].title;
            }
            return DockManager.appDisplayName(root.tile.appClass) || root.tile.entry?.name || "";
        }
        if (root.labelMode === "name") {
            return DockManager.appDisplayName(root.tile.appClass) || root.tile.entry?.name || "";
        }
        return "";
    }
    readonly property bool hasLabel: root.labelText.length > 0
    readonly property real calculatedLabelWidth: {
        if (!root.hasLabel)
            return 0;
        if (root.fixedLabelWidth)
            return Math.max(20, root.labelWidth);
        return Math.min(Math.max(20, root.maxLabelWidth), Math.ceil(Math.max(labelMetrics.advanceWidth, labelMetrics.width)) + 1);
    }
    property real displayedLabelWidth: root.calculatedLabelWidth
    readonly property real labelExtraWidth: root.displayedLabelWidth > 0
        ? (root.displayedLabelWidth + (Tokens.spacing.small + Tokens.padding.small) * Math.min(1, root.displayedLabelWidth / 20))
        : 0

    readonly property real baseWidth: root.isHorizontal
        ? (root.itemSize + root.labelExtraWidth)
        : root.itemSize
    readonly property real baseHeight: root.itemSize
    property real currentScale: root.magnificationScale
    readonly property real tileScale: root.currentScale

    signal activateRequested()

    // Both the item's own hover state and the state layer's enter report the
    // pointer arriving, so the decision to open the preview lives in one place.
    function openDockHover(): void {
        if (!root.popouts || root.popouts.hoverSuppressed || !root.previewOnHover)
            return;
        if (root.popouts.hasCurrent && (root.popouts.currentName === "dockcontext" || root.popouts.currentName === "dockbgcontext" || root.popouts.currentName === "osiconcontext"))
            return;
        root.popouts.sourcePanel = root.sourcePanel;
        root.popouts.currentName = "dockhover";
        root.popouts.currentCenter = root.isHorizontal
            ? delegateItem.mapToItem(null, delegateItem.width / 2, 0).x
            : (delegateItem.mapToItem(null, 0, delegateItem.height / 2).y ?? 0);
        root.popouts.dockModel = root.tile;
        root.popouts.hasCurrent = true;
    }
    function openDockHoverIfHovered(): void {
        if (root.isHovered)
            root.openDockHover();
    }

    // Deferred: opening the preview moves the popouts, which can change what isHovered
    // reads while it is still being evaluated (a binding loop on isHovered).
    onIsHoveredChanged: {
        if (root.isHovered)
            Qt.callLater(root.openDockHoverIfHovered);
    }

    Component.onCompleted: {
        if (root.animateOnLoad && root.startupAnimEnabled)
            startupAnim.start();
    }

    width: root.isHorizontal ? Math.round(root.baseWidth * root.tileScale) : root.baseWidth
    height: !root.isHorizontal ? Math.round(root.baseHeight * root.tileScale) : root.baseHeight
    implicitWidth: root.width
    implicitHeight: root.height
    z: dragArea.held ? 999 : Math.round(root.currentScale * 100)

    states: [
        State {
            name: "bottom"
            when: root.position === "bottom"

            AnchorChanges {
                target: delegateItem
                anchors.top: undefined
                anchors.bottom: root.bottom
                anchors.left: undefined
                anchors.right: undefined
                anchors.horizontalCenter: root.horizontalCenter
                anchors.verticalCenter: undefined
            }

            AnchorChanges {
                target: indicatorContainer
                anchors.top: undefined
                anchors.bottom: delegateItem.bottom
                anchors.left: undefined
                anchors.right: undefined
                anchors.horizontalCenter: iconContainer.horizontalCenter
                anchors.verticalCenter: undefined
            }
        },
        State {
            name: "top"
            when: root.position === "top"

            AnchorChanges {
                target: delegateItem
                anchors.top: root.top
                anchors.bottom: undefined
                anchors.left: undefined
                anchors.right: undefined
                anchors.horizontalCenter: root.horizontalCenter
                anchors.verticalCenter: undefined
            }

            AnchorChanges {
                target: indicatorContainer
                anchors.top: delegateItem.top
                anchors.bottom: undefined
                anchors.left: undefined
                anchors.right: undefined
                anchors.horizontalCenter: iconContainer.horizontalCenter
                anchors.verticalCenter: undefined
            }
        },
        State {
            name: "left"
            when: root.position === "left"

            AnchorChanges {
                target: delegateItem
                anchors.top: undefined
                anchors.bottom: undefined
                anchors.left: root.left
                anchors.right: undefined
                anchors.horizontalCenter: undefined
                anchors.verticalCenter: root.verticalCenter
            }

            AnchorChanges {
                target: indicatorContainer
                anchors.top: undefined
                anchors.bottom: undefined
                anchors.left: delegateItem.left
                anchors.right: undefined
                anchors.horizontalCenter: undefined
                anchors.verticalCenter: iconContainer.verticalCenter
            }
        },
        State {
            name: "right"
            when: root.position === "right"

            AnchorChanges {
                target: delegateItem
                anchors.top: undefined
                anchors.bottom: undefined
                anchors.left: undefined
                anchors.right: root.right
                anchors.horizontalCenter: undefined
                anchors.verticalCenter: root.verticalCenter
            }

            AnchorChanges {
                target: indicatorContainer
                anchors.top: undefined
                anchors.bottom: undefined
                anchors.left: undefined
                anchors.right: delegateItem.right
                anchors.horizontalCenter: undefined
                anchors.verticalCenter: iconContainer.verticalCenter
            }
        }
    ]

    Behavior on currentScale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on displayedLabelWidth {
        Anim {
            type: Anim.FastSpatial
        }
    }

    SequentialAnimation {
        id: startupAnim

        PauseAnimation {
            duration: Math.min(root.index, 20) * root.startupStagger
        }

        ParallelAnimation {
            Anim {
                target: root
                property: "startupOffset"
                from: Math.round(root.itemSize * 0.9)
                to: 0
                type: Anim.DefaultSpatial
            }

            Anim {
                target: root
                property: "startupOpacity"
                from: 0
                to: 1
                type: Anim.DefaultEffects
            }
        }
    }

    TextMetrics {
        id: labelMetrics

        font: labelTextItem.font
        text: root.labelText
    }

    DropArea {
        anchors.fill: parent
        anchors.margins: Tokens.padding.small

        onEntered: drag => {
            const from = drag.source.delegateIndex;
            const to = root.index;
            if (from !== undefined && to !== undefined && from !== to) {
                DockManager.moveTile(root.screenName, from, to, root.sourcePanel);
            }
        }
    }

    Item {
        id: delegateItem

        property int delegateIndex: root.index

        property bool isActive: root.tile?.focused ?? false

        property bool hasWindows: (root.tile?.toplevels?.length ?? 0) > 0

        readonly property var badge: {
            const dummy = LauncherEntry.revision;
            if (!root.tile || !root.showBadges)
                return null;
            return LauncherEntry.forApp(root.tile.appClass || root.tile.id);
        }

        width: root.isHorizontal ? root.width : Math.round(root.baseWidth * root.tileScale)
        height: root.isHorizontal ? Math.round(root.baseHeight * root.tileScale) : root.height
        opacity: root.startupOpacity
        transform: Translate {
            x: root.position === "left" ? -root.startupOffset : (root.position === "right" ? root.startupOffset : 0)
            y: root.position === "bottom" ? root.startupOffset : (root.position === "top" ? -root.startupOffset : 0)
        }

        Drag.active: dragArea.held
        Drag.source: delegateItem
        Drag.hotSpot.x: width / 2
        Drag.hotSpot.y: height / 2

        states: [
            State {
                when: dragArea.held

                ParentChange {
                    target: delegateItem
                    parent: root.listView || root.parent
                }
                PropertyChanges {
                    target: delegateItem
                    opacity: 0.8
                    z: 999
                }
            }
        ]

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.medium
            color: Colours.palette.m3onSurface
            opacity: delegateItem.isActive ? 0.1 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        StyledRect {
            id: hoverHighlight

            anchors.fill: parent
            radius: Tokens.rounding.medium
            color: Colours.palette.m3onSurface
            opacity: root.isHovered ? 0.12 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.medium
            color: Colours.palette.m3error
            opacity: (delegateItem.badge?.urgent ?? false) ? 0.35 : 0

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        StateLayer {
            id: stateLayer

            anchors.fill: parent
            radius: Tokens.rounding.medium
            acceptedButtons: Qt.NoButton
            showHoverBackground: false

            onEntered: root.openDockHover()
        }

        MouseArea {
            id: dragArea

            property bool held: false

            anchors.fill: parent
            drag.target: held ? delegateItem : null
            drag.axis: root.isHorizontal ? Drag.XAxis : Drag.YAxis
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onPressed: mouse => {
                held = true;
                DockManager.beginReorder(root.screenName, root.sourcePanel);
                stateLayer.press(mouse.x, mouse.y);
            }

            onClicked: mouse => {
                if (mouse.button === Qt.LeftButton) {
                    if (root.tile && root.tile.isPinned && Tokens.anim.enabled) {
                        bounceAnim.start();
                    }
                    if (root.tile) {
                        DockManager.activate(root.tile, root.sourcePanel);
                    }
                    root.activateRequested();
                } else if (mouse.button === Qt.RightButton && root.popouts) {
                    root.popouts.sourcePanel = root.sourcePanel;
                    root.popouts.currentName = "dockcontext";
                    root.popouts.currentCenter = root.isHorizontal
                        ? delegateItem.mapToItem(null, delegateItem.width / 2, 0).x
                        : (delegateItem.mapToItem(null, 0, delegateItem.height / 2).y ?? 0);
                    root.popouts.dockModel = root.tile;
                    root.popouts.hasCurrent = true;
                }
            }

            onReleased: {
                held = false;
                delegateItem.x = 0;
                delegateItem.y = 0;
                DockManager.endReorder(root.screenName, root.sourcePanel);
            }

            onCanceled: {
                held = false;
                delegateItem.x = 0;
                delegateItem.y = 0;
                DockManager.cancelReorder(root.screenName, root.sourcePanel);
            }
        }

        Item {
            id: iconContainer

            width: Math.round(root.itemSize * root.tileScale)
            height: Math.round(root.itemSize * root.tileScale)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            transform: [
                Translate {
                    x: launchIndicator.bounceOffsetX
                    y: launchIndicator.bounceOffsetY
                },
                Scale {
                    origin.x: iconContainer.width / 2
                    origin.y: root.position === "top" ? 0 : iconContainer.height
                    xScale: launchIndicator.bounceScaleX
                    yScale: launchIndicator.bounceScaleY
                }
            ]

            CachingIconImage {
                id: icon

                anchors.centerIn: parent
                implicitSize: root.iconMaxSize
                width: root.iconMaxSize
                height: root.iconMaxSize
                scale: root.currentScale / root.maxMag
                cacheSourceSize: Qt.size(root.iconCacheExtent, root.iconCacheExtent)
                source: root.tile ? WinIcons.sourceFor(root.tile.entry, root.tile.appClass, root.tile.iconName, root.tile.pid ?? 0) : ""
                visible: !root.recolourIcons

                SequentialAnimation {
                    id: bounceAnim

                    NumberAnimation {
                        target: delegateItem
                        property: "scale"
                        to: 0.94
                        duration: Tokens.anim.durations.expressiveFastSpatial
                        easing: Tokens.anim.expressiveFastSpatial
                    }
                    NumberAnimation {
                        target: delegateItem
                        property: "scale"
                        to: 1
                        duration: Tokens.anim.durations.expressiveFastSpatial
                        easing: Tokens.anim.expressiveFastSpatial
                    }
                }
            }

            ColouredIcon {
                anchors.centerIn: parent
                implicitSize: root.iconMaxSize
                width: root.iconMaxSize
                height: root.iconMaxSize
                scale: root.currentScale / root.maxMag
                source: visible ? icon.source : ""
                colour: Colours.palette.m3secondary
                layer.enabled: visible
                visible: root.recolourIcons
            }
        }

        Text {
            id: labelTextItem

            visible: root.isHorizontal && root.displayedLabelWidth > 1
            anchors.left: iconContainer.right
            anchors.leftMargin: Math.round(Tokens.spacing.small * root.currentScale)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(root.displayedLabelWidth * root.currentScale)
            text: root.labelText
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: delegateItem.isActive ? Colours.palette.m3primary : Colours.palette.m3onSurface
            font: Tokens.font.label.builders.medium.size(Math.max(6, Math.round(root.labelSize * root.currentScale))).build()
        }

        DockLaunchIndicator {
            id: launchIndicator

            anchors.centerIn: iconContainer
            width: Math.round(root.iconSize * root.currentScale)
            height: Math.round(root.iconSize * root.currentScale)
            isLaunching: root.isLaunching
            style: root.launchingStyle
            position: root.position
            currentScale: root.currentScale
        }

        StyledRect {
            id: countBadge

            readonly property int badgeMaxHeight: Math.max(12, Math.round(root.iconSize * root.maxMag * 0.55))
            readonly property int dotMaxSize: Math.max(6, Math.round(badgeMaxHeight * 0.75))
            readonly property bool asDot: (delegateItem.badge?.count ?? 0) <= 0
            readonly property real badgeScale: root.currentScale / root.maxMag

            visible: root.showBadges && (delegateItem.badge?.countVisible ?? false)
            color: Colours.palette.m3error
            radius: Tokens.rounding.full
            width: asDot ? dotMaxSize : Math.max(badgeMaxHeight, Math.ceil(badgeLabel.implicitWidth + badgeMaxHeight * 0.55))
            height: asDot ? dotMaxSize : badgeMaxHeight
            transformOrigin: Item.TopRight
            scale: badgeScale
            anchors.right: iconContainer.right
            anchors.top: iconContainer.top
            anchors.rightMargin: Math.round((iconContainer.width - root.iconSize * root.currentScale) / 2) - Math.round(height * badgeScale * 0.25)
            anchors.topMargin: Math.round((iconContainer.height - root.iconSize * root.currentScale) / 2) - Math.round(height * badgeScale * 0.25)

            Text {
                id: badgeLabel

                anchors.fill: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                visible: !countBadge.asDot
                text: {
                    const count = delegateItem.badge?.count ?? 0;
                    if (count > 9999) return "9k+";
                    if (count > 999) return `${Math.floor(count / 1000)}k`;
                    return `${count}`;
                }
                color: Colours.palette.m3onError
                font: Tokens.font.label.builders.small.size(Math.max(6, Math.round(countBadge.badgeMaxHeight * 0.62))).weight(Font.DemiBold).build()
            }
        }

        StyledRect {
            id: progressBar

            visible: root.showBadges && (delegateItem.badge?.progressVisible ?? false)
            anchors.top: iconContainer.bottom
            anchors.topMargin: Math.max(1, Math.round(1 * root.currentScale))
            anchors.horizontalCenter: iconContainer.horizontalCenter
            width: Math.round(root.iconSize * root.currentScale)
            height: Math.max(2, Math.round(3 * root.currentScale))
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3onSurface, 0.15)

            StyledRect {
                width: Math.round(parent.width * (delegateItem.badge?.progress ?? 0))
                height: parent.height
                radius: parent.radius
                color: Colours.palette.m3primary
            }
        }

        Item {
            id: indicatorContainer

            visible: root.activeIndicators && root.indicatorStyle !== "none" && delegateItem.hasWindows
            height: root.isHorizontal ? root.indicatorThickness : undefined
            width: !root.isHorizontal ? root.indicatorThickness : undefined

            ListView {
                id: indicatorList

                anchors.centerIn: parent
                spacing: Math.max(1, Math.round(root.iconSize * 0.05 * root.currentScale))
                orientation: root.isHorizontal ? ListView.Horizontal : ListView.Vertical
                interactive: false
                width: root.isHorizontal ? contentWidth : root.indicatorThickness
                height: root.isHorizontal ? root.indicatorThickness : contentHeight

                model: {
                    if (!root.tile || root.indicatorStyle === "none") return 0;
                    if (root.indicatorStyle === "bar") return 1;
                    return Math.min(3, root.tile.toplevels.length);
                }

                delegate: Rectangle {
                    required property int index

                    readonly property real barLength: Math.max(4, Math.round(root.iconSize * 0.7 * root.currentScale))
                    readonly property real dotSize: Math.max(2, Math.round(root.iconSize * 0.1 * root.currentScale))
                    readonly property real pillActive: Math.max(4, Math.round(root.iconSize * 0.32 * root.currentScale))
                    readonly property real pillInactive: Math.max(2, Math.round(root.iconSize * 0.12 * root.currentScale))

                    width: {
                        if (root.indicatorStyle === "bar")
                            return root.isHorizontal ? barLength : root.indicatorThickness;
                        if (root.indicatorStyle === "dot")
                            return dotSize;
                        return root.isHorizontal ? ((index === 0 && delegateItem.isActive) ? pillActive : pillInactive) : root.indicatorThickness;
                    }
                    height: {
                        if (root.indicatorStyle === "bar")
                            return root.isHorizontal ? root.indicatorThickness : barLength;
                        if (root.indicatorStyle === "dot")
                            return dotSize;
                        return root.isHorizontal ? root.indicatorThickness : ((index === 0 && delegateItem.isActive) ? pillActive : pillInactive);
                    }
                    radius: root.indicatorStyle === "bar" ? Math.max(1, Math.round(root.indicatorThickness / 2)) : Tokens.rounding.full
                    color: delegateItem.isActive ? Colours.palette.m3primary : Colours.palette.m3onSurface

                    Behavior on width {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }
                    Behavior on height {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }
                    Behavior on color {
                        CAnim {}
                    }
                }
            }
        }
    }
}
