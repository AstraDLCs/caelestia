pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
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

    function syncPlaying(): void {
        root.playing = root.active && root.autoplay;
    }

    visible: root.hasSource
    implicitHeight: root.visible ? layout.implicitHeight : 0

    onActiveChanged: root.syncPlaying()
    onAutoplayChanged: root.syncPlaying()
    onSourceChanged: root.syncPlaying()
    Component.onCompleted: root.syncPlaying()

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
                playing: root.playing && Tokens.anim.enabled
                fillMode: Image.PreserveAspectFit
            }

            LazyVideo {
                id: video

                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                active: root.active && root.isVideo
                paused: !root.playing
                source: root.source
                fillMode: Image.PreserveAspectFit
            }

            WhatsNewIconAction {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.padding.small
                visible: root.active && root.isVideo
                icon: root.playing ? "pause" : "play_arrow"
                description: root.playing ? qsTr("Pause preview") : qsTr("Play preview")
                padding: Tokens.padding.small
                onClicked: root.playing = !root.playing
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
