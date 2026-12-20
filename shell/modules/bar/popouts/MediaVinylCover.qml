pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.components.images
import qs.components.widgets
import qs.services

Item {
    id: root

    required property bool available
    required property bool isPlaying
    required property string artUrl

    property real scaleOffset: 1.0
    property real coverSize: 188 * root.scaleOffset
    readonly property real vinylOffset: Math.round(root.coverSize * 0.5)

    implicitWidth: root.coverSize + root.vinylOffset
    implicitHeight: root.coverSize

    VinylDisc {
        visible: root.available
        anchors.verticalCenter: parent.verticalCenter
        x: root.coverSize * 0.5
        width: root.coverSize
        height: width
        isPlaying: root.isPlaying
        artUrl: root.artUrl
        discColor: "#17171b"
        discBorderWidth: 1
        discBorderColor: Qt.alpha("#ffffff", 0.18)
        grooveRatios: [0.92, 0.82, 0.72, 0.62, 0.52]
        grooveColor: Qt.alpha("#ffffff", 0.10)
        labelRatio: 0.36
        labelColor: Colours.palette.m3surfaceContainerHighest
        artScale: 1.4143
        showFallbackIcon: false
        minSpindleSize: 5
        spindleBorderColor: Qt.alpha("#ffffff", 0.16)
    }

    Item {
        id: coverFrame

        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: root.coverSize
        height: width

        layer.enabled: true
        layer.effect: Mask {
            maskSource: coverMask

            Rectangle {
                id: coverMask

                layer.enabled: true
                visible: false
                implicitWidth: coverFrame.width
                implicitHeight: coverFrame.height
                radius: Tokens.rounding.small * root.scaleOffset
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Colours.palette.m3surfaceContainerHighest
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: "music_note"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.builders.large.scale(1.6 * root.scaleOffset).build()
        }

        FadeImage {
            anchors.fill: parent
            source: root.artUrl
        }
    }
}
