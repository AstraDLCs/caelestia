pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import qs.components.effects
import qs.services

Item {
    id: root

    required property var entry
    property bool materialYou: false
    property bool vibrant: false
    property real vibrancy: 1.0
    property bool rounded: DesktopLayout.roundIcons
    property bool failed: false

    readonly property bool tinted: !!root.entry && root.entry.iconIsTintable(root.materialYou) && !failed
    readonly property alias status: image.status

    onEntryChanged: failed = false
    onMaterialYouChanged: failed = false

    Image {
        id: image

        anchors.fill: parent
        source: !root.entry || !root.visible ? "" : root.failed ? root.entry.fallbackIconSource() : root.entry.iconSource(root.materialYou)
        sourceSize.width: width
        sourceSize.height: height
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        visible: !clip.active
        layer.enabled: root.visible && root.tinted
        layer.effect: Colouriser {
            sourceColor: "black"
            colorizationColor: {
                const c = Colours.palette.m3primary;
                if (root.vibrant)
                    return Qt.hsla(c.hslHue, Math.max(0.0, Math.min(1.0, root.vibrancy)), Math.max(0.4, Math.min(0.6, c.hslLightness)), c.a);
                return c;
            }
        }

        onStatusChanged: {
            // A picture that cannot be read falls back to the generic image icon.
            if (status === Image.Error && (root.materialYou || root.entry?.isImage) && !root.failed)
                root.failed = true;
        }
    }

    Loader {
        id: clip

        anchors.fill: parent
        active: root.visible && root.rounded && !root.tinted && image.status === Image.Ready

        sourceComponent: MultiEffect {
            source: image
            maskEnabled: true
            maskSource: mask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
    }

    Item {
        id: mask

        anchors.fill: parent
        visible: false
        layer.enabled: clip.active
        layer.smooth: true

        Rectangle {
            anchors.centerIn: parent
            width: image.paintedWidth > 0 ? image.paintedWidth : parent.width
            height: image.paintedHeight > 0 ? image.paintedHeight : parent.height
            radius: Math.min(width, height) * 0.24
        }
    }

    Connections {
        function onShowPreviewsChanged() {
            root.failed = false;
        }

        target: DesktopLayout
    }
}
