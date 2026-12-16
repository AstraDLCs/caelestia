pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.images
import qs.services
import qs.utils
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property var list

    readonly property bool selected: modelData.key === Windows.selectedKey
    readonly property string titlePolicy: GlobalConfig.tabSwitch.titleVisibility

    function activate(): void {
        Windows.accept(modelData.key);
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: Windows.labelFor(modelData, false)
    Accessible.selected: selected

    width: list.itemWidth
    implicitWidth: previewBox.maxW + Tokens.padding.largeIncreased * 2
    implicitHeight: list.implicitHeight
    scale: selected ? 1 : 0.8
    opacity: 1
    z: selected ? 1 : 0

    Component.onCompleted: {
        if (root.modelData) {
            WinIcons.request(root.modelData.class, root.modelData.title, root.modelData.pid ?? 0, root.modelData.address ? String(root.modelData.address) : "");
        }
    }

    WindowSwitcherHover {
        id: tileHover

        entryKey: root.modelData.key
    }

    StateLayer {
        anchors.leftMargin: -Tokens.padding.large
        anchors.rightMargin: -Tokens.padding.large
        radius: Tokens.rounding.medium
        onClicked: root.activate()
    }

    StyledRect {
        id: shadowRect

        anchors.fill: previewBox
        radius: previewBox.radius
        color: "transparent"
        opacity: root.selected ? 1 : 0

        Behavior on opacity {
            Anim { type: Anim.FastEffects }
        }
    }

    StyledClippingRect {
        id: previewBox

        readonly property real windowAspect: {
            const size = root.modelData?.size;
            if (size && size.length >= 2) {
                const w = size[0];
                const h = size[1];
                if (w > 0 && h > 0) return w / h;
            }
            return 16.0 / 9.0;
        }
        readonly property real maxW: root.list.previewWidth
        readonly property real maxH: root.list.previewHeight

        anchors.horizontalCenter: parent.horizontalCenter
        y: Tokens.padding.large + (maxH - height) / 2
        implicitWidth: {
            const h = maxW / windowAspect;
            if (h > maxH) return maxH * windowAspect;
            return maxW;
        }
        implicitHeight: {
            const w = maxH * windowAspect;
            if (w > maxW) return maxW / windowAspect;
            return maxH;
        }
        color: "transparent"
        radius: Tokens.rounding.medium

        WindowPreview {
            anchors.fill: parent
            address: root.modelData?.address ?? ""
            active: GlobalConfig.tabSwitch.livePreviews && root.x + root.width > root.list.contentX
                && root.x < root.list.contentX + root.list.width
            fallbackIcon: root.modelData ? WinIcons.sourceForClient(root.modelData) : ""
            sourceAspect: previewBox.windowAspect
        }
    }

    // Portrait previews can be narrower than the three controls. Let the
    // controls use the full card without clipping them to the live image.
    WindowSwitcherActions {
        x: Math.max((root.width - width) / 2, previewBox.x + previewBox.width - width - Tokens.padding.small)
        y: Tokens.padding.large + Tokens.padding.small
        availableWidth: root.list.previewWidth - Tokens.padding.small * 2
        availableHeight: root.list.previewHeight - Tokens.padding.small * 2
        entry: root.modelData
        hovered: tileHover.hovered
        selected: root.selected
    }

    StyledText {
        id: label

        y: Tokens.padding.large + root.list.previewHeight + Tokens.spacing.small / 2
        anchors.horizontalCenter: parent.horizontalCenter
        width: previewBox.maxW - Tokens.padding.medium * 2
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        visible: root.titlePolicy !== "never" && (root.titlePolicy !== "selected" || root.selected)
        text: Windows.labelFor(root.modelData, false)
        font: Tokens.font.body.medium
    }

    Behavior on scale {
        Anim { type: Anim.FastSpatial }
    }
}

