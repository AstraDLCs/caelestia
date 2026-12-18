pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.images
import qs.services

Item {
    id: root

    property url source: ""
    property bool isVideo: false
    property bool active: false
    property bool autoplay: true
    property bool hero: false
    property bool transparent: false
    property string caption: ""
    property string accessibleLabel: ""

    property bool playing: false

    readonly property bool hasSource: String(root.source) !== ""
    readonly property real mediaHeight: root.hero ? 220 : 190

    visible: root.hasSource
    implicitHeight: root.visible ? layout.implicitHeight : 0

    onActiveChanged: root.playing = root.active ? root.autoplay : false
    onSourceChanged: {
        if (root.active)
            root.playing = root.autoplay;
    }

    Component.onCompleted: {
        if (root.active)
            root.playing = root.autoplay;
    }

    ColumnLayout {
        id: layout

        width: parent.width
        spacing: Tokens.spacing.small

        Item {
            id: frame

            Layout.fillWidth: true
            Layout.preferredHeight: root.mediaHeight
            Layout.minimumHeight: root.mediaHeight

            Accessible.role: root.caption === "" ? Accessible.StaticText : Accessible.NoRole
            Accessible.name: root.caption === "" ? (root.accessibleLabel !== "" ? qsTr("%1 preview").arg(root.accessibleLabel) : qsTr("Preview")) : ""

            StyledRect {
                anchors.fill: parent
                visible: !root.transparent
                opacity: 0.55
                radius: root.hero ? Tokens.rounding.largeIncreased : Tokens.rounding.medium
                color: Colours.layer(Colours.palette.m3surface, 2)
                antialiasing: true
            }

            AnimatedImage {
                id: still

                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                visible: root.active && !root.isVideo
                source: visible ? root.source : ""
                asynchronous: true
                playing: visible && Tokens.anim.enabled
                fillMode: Image.PreserveAspectFit
            }

            LazyVideo {
                id: video

                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                active: root.active && root.isVideo && root.playing
                source: root.source
                fillMode: Image.PreserveAspectFit
            }

            IconButton {
                id: playButton

                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.padding.small
                visible: root.active && root.isVideo
                type: IconButton.Tonal
                icon: root.playing ? "pause" : "play_arrow"
                accessibleName: root.playing ? qsTr("Pause preview") : qsTr("Play preview")
                padding: Tokens.padding.small
                onClicked: root.playing = !root.playing

                Loader {
                    asynchronous: true
                    active: root.isVideo
                    width: 0
                    height: 0

                    sourceComponent: Component {
                        Tooltip {
                            target: playButton
                            text: playButton.accessibleName
                        }
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.caption !== ""
            text: root.caption
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }
    }
}
