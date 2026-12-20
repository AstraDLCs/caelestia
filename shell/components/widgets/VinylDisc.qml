pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.images
import qs.services

Item {
    id: root

    required property bool isPlaying
    required property string artUrl

    property real targetSpinSpeed: 22.5
    property color discColor: Colours.palette.m3surfaceContainerHighest
    property int discBorderWidth: Math.max(1, Math.round(root.width * 0.01))
    property color discBorderColor: Qt.alpha(Colours.palette.m3outline, 0.5)
    property list<real> grooveRatios: [0.61, 0.675, 0.74, 0.805, 0.87]
    property color grooveColor: Qt.alpha(Colours.palette.m3outline, 0.28)
    property real grooveOpacity: 1.0
    property real labelRatio: 0.42
    property color labelColor: Colours.palette.m3primaryContainer
    property list<real> labelRingRatios: []
    property real artScale: 1.36
    property bool showFallbackIcon: true
    property int minSpindleSize: 4
    property color spindleColor: Colours.palette.m3surfaceContainer
    property color spindleBorderColor: Qt.alpha(Colours.palette.m3outline, 0.6)

    Item {
        id: spin

        property real spinSpeed: root.visible && root.isPlaying && Tokens.anim.enabled ? root.targetSpinSpeed : 0

        anchors.fill: parent

        Behavior on spinSpeed {
            NumberAnimation {
                duration: Tokens.anim.enabled ? 1100 : 0
                easing.type: Easing.InOutQuad
            }
        }

        FrameAnimation {
            running: root.visible && Tokens.anim.enabled && (root.isPlaying || spin.spinSpeed > 0.01)
            onTriggered: spin.rotation = (spin.rotation + spin.spinSpeed * frameTime) % 360
        }

        Rectangle {
            anchors.fill: parent
            radius: Tokens.rounding.full
            color: root.discColor
            border.width: root.discBorderWidth
            border.color: root.discBorderColor
        }

        Repeater {
            model: root.grooveRatios

            Rectangle {
                required property real modelData

                anchors.centerIn: parent
                width: root.width * modelData
                height: width
                radius: Tokens.rounding.full
                color: "transparent"
                border.width: 1
                border.color: root.grooveColor
                opacity: root.grooveOpacity
            }
        }

        StyledClippingRect {
            anchors.centerIn: parent
            width: root.width * root.labelRatio
            height: width
            radius: Tokens.rounding.full
            color: root.labelColor

            Repeater {
                model: root.labelRingRatios

                Rectangle {
                    required property real modelData

                    anchors.centerIn: parent
                    width: parent.width * modelData
                    height: width
                    radius: Tokens.rounding.full
                    color: "transparent"
                    border.width: 1
                    border.color: Colours.palette.m3onPrimaryContainer
                    opacity: 0.28
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                visible: root.showFallbackIcon && art.status !== Image.Ready
                text: "music_note"
                color: Colours.palette.m3onPrimaryContainer
                fontStyle: Tokens.font.icon.builders.large.scale(Math.max(0.5, root.width / 220)).build()
            }

            FadeImage {
                id: art

                anchors.fill: parent
                scale: root.artScale
                source: root.visible ? root.artUrl : ""
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(root.minSpindleSize, Math.round(root.width * 0.035))
            height: width
            radius: Tokens.rounding.full
            color: root.spindleColor
            border.width: 1
            border.color: root.spindleBorderColor
        }
    }
}
