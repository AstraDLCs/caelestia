pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.images
import qs.services
import qs.modules.launcher.services

// A window in the grid layout: its preview fills the rect the layout engine
// assigned, with the title and close button appearing on hover or selection.
Item {
    id: root

    required property var modelData
    required property bool compact
    required property bool inView
    property bool selected: false

    readonly property real windowAspect: {
        const size = root.modelData?.size;
        if (size && size.length >= 2) {
            const w = size[0];
            const h = size[1];
            if (w > 0 && h > 0)
                return w / h;
        }
        return 16.0 / 9.0;
    }

    readonly property string appIconSource: root.modelData ? WinIcons.sourceForClient(root.modelData) : ""
    // Without a live frame, WindowPreview already displays the app icon.
    readonly property bool showAppIcon: preview.hasStream && root.appIconSource.length > 0
    readonly property string titlePolicy: GlobalConfig.tabSwitch.titleVisibility
    readonly property bool showTitle: root.titlePolicy !== "never" && (root.titlePolicy === "always"
        || root.selected || (root.titlePolicy === "layout" && (root.compact || tileHover.hovered)))

    Accessible.role: Accessible.ListItem
    Accessible.name: Windows.labelFor(modelData, false)
    Accessible.selected: selected
    z: root.selected ? 1 : 0

    Component.onCompleted: {
        if (root.modelData)
            WinIcons.request(root.modelData.class, root.modelData.title, root.modelData.pid ?? 0, root.modelData.address ? String(root.modelData.address) : "");
    }

    WindowSwitcherHover {
        id: tileHover

        entryKey: root.modelData.key
    }

    StateLayer {
        anchors.fill: previewBox
        radius: previewBox.radius
        onClicked: Windows.accept(root.modelData.key)
    }

    StyledClippingRect {
        id: previewBox

        anchors.fill: parent
        radius: Tokens.rounding.medium

        WindowPreview {
            id: preview

            // In a short grid tile the fallback fits alongside the buttons.
            // Live frames still fill the tile behind both overlays.
            readonly property bool insetActions: !hasStream && actions.visible
            readonly property bool besideActions: insetActions && !root.compact
                && previewBox.height - anchors.bottomMargin - actions.height - actions.y < Tokens.padding.large * 2

            anchors.fill: parent
            anchors.topMargin: insetActions && !besideActions ? actions.height + actions.y : 0
            anchors.rightMargin: besideActions ? actions.width + actions.anchors.margins
                : countBadge.visible ? countBadge.width + countBadge.anchors.margins : 0
            anchors.bottomMargin: !hasStream && root.showTitle ? caption.height + caption.anchors.margins : 0
            address: root.modelData?.address ?? ""
            active: root.inView && !root.compact && GlobalConfig.tabSwitch.livePreviews
            fallbackScale: root.compact || besideActions ? 0.72 : 0.5
            fallbackIcon: root.appIconSource
            sourceAspect: root.windowAspect
        }
    }

    StyledRect {
        anchors.fill: previewBox
        radius: previewBox.radius
        border.width: root.selected ? 2 : 0
        border.color: Colours.palette.m3primary

        Behavior on border.width {
            Anim { type: Anim.FastEffects }
        }
    }

    StyledRect {
        id: caption

        readonly property bool iconOnly: root.showAppIcon && !root.showTitle

        anchors.left: previewBox.left
        anchors.bottom: previewBox.bottom
        anchors.margins: root.compact ? Tokens.padding.extraSmall : Tokens.padding.small
        width: iconOnly ? height : previewBox.width - anchors.margins * 2
        height: root.compact ? label.implicitHeight + Tokens.padding.extraSmall
            : Math.max(label.implicitHeight, root.showAppIcon ? appIcon.implicitHeight : 0) + Tokens.padding.small * 2
        radius: Tokens.rounding.small
        color: root.compact ? "transparent" : Colours.palette.m3surfaceContainer
        opacity: root.showTitle || root.showAppIcon ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            Anim {}
        }

        CachingIconImage {
            id: appIcon

            anchors.left: parent.left
            anchors.leftMargin: root.showTitle ? Tokens.padding.small : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            implicitSize: Tokens.padding.medium * 2
            source: root.appIconSource
            visible: root.showAppIcon
        }

        StyledText {
            id: label

            anchors.fill: parent
            anchors.leftMargin: root.showAppIcon ? appIcon.width + Tokens.padding.small * 2 : anchors.rightMargin
            anchors.rightMargin: root.compact ? Tokens.padding.extraSmall : Tokens.padding.medium
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: root.compact ? Text.AlignHCenter : Text.AlignLeft
            elide: Text.ElideRight
            visible: !caption.iconOnly && root.titlePolicy !== "never"
            text: Windows.labelFor(root.modelData, root.compact)
            font: Tokens.font.body.small
        }
    }

    Badge {
        id: countBadge

        anchors.top: previewBox.top
        anchors.right: previewBox.right
        anchors.margins: Tokens.padding.extraSmall
        visible: root.compact && root.modelData.windowCount > 1
        text: String(root.modelData.windowCount)
    }

    WindowSwitcherActions {
        id: actions

        anchors.top: previewBox.top
        anchors.right: previewBox.right
        anchors.margins: root.compact ? Tokens.padding.extraSmall : Tokens.padding.small
        availableWidth: previewBox.width - anchors.margins * 2
        availableHeight: (root.showTitle || root.showAppIcon ? caption.y : previewBox.height)
            - anchors.margins - (root.compact ? Tokens.padding.large * 2 : Tokens.spacing.extraSmall)
        entry: root.modelData
        hovered: tileHover.hovered
        selected: root.selected
        z: 2
    }
}
