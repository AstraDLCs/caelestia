pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.images
import qs.services
import "PluginManifest.js" as Manifest

ConnectedRect {
    id: root

    property var sources: []

    readonly property real frameHeight: 200

    visible: root.sources.length > 0
    first: true
    last: true
    implicitHeight: flick.height + Tokens.padding.medium * 2

    StyledFlickable {
        id: flick

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.medium
        height: root.frameHeight
        contentWidth: frames.implicitWidth
        contentHeight: frames.implicitHeight
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        StyledScrollBar.horizontal: StyledScrollBar {
            flickable: flick
            orientation: Qt.Horizontal
        }

        Row {
            id: frames

            spacing: Tokens.spacing.medium

            Repeater {
                model: root.sources

                delegate: StyledClippingRect {
                    id: frame

                    required property string modelData
                    required property int index

                    width: root.sources.length === 1 ? flick.width : Math.round(root.frameHeight * 16 / 9)
                    height: root.frameHeight
                    radius: Tokens.rounding.large
                    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                    AnimatedImage {
                        anchors.fill: parent
                        visible: !Manifest.isVideo(frame.modelData)
                        source: visible ? frame.modelData : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        playing: visible
                    }

                    LazyVideo {
                        anchors.fill: parent
                        active: Manifest.isVideo(frame.modelData)
                        source: frame.modelData
                        fillMode: Image.PreserveAspectFit
                    }
                }
            }
        }
    }
}
