pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.images
import qs.services
import qs.utils
import qs.modules.nexus
import qs.modules.dashboard.media

Item {
    id: root

    required property var popouts

    property real scaleOffset: 1.0
    property real fontScale: 1.0
    property bool _isSidebarOpen: false

    readonly property MprisPlayer player: Players.sourcePlayer(Config.bar.media.excludedSources)
    readonly property string sourceName: Players.getIdentity(root.player)
    readonly property bool isPlaying: player?.isPlaying ?? false
    readonly property bool available: player !== null
    readonly property string artUrl: root.available ? Players.getArtUrl(root.player) : ""
    readonly property real progress: (root.player?.length ?? 0) > 0 ? Math.min(1, Math.max(0, root.player.position / root.player.length)) : 0
    readonly property string trackTitle: root.player?.trackTitle || qsTr("Nothing playing")
    readonly property string trackSubtitle: {
        if (!root.player)
            return qsTr("No media");
        const artist = root.player.trackArtist || qsTr("Unknown artist");
        return root.player.trackAlbum ? `${artist} · ${root.player.trackAlbum}` : artist;
    }

    readonly property real coverSize: 188 * root.scaleOffset
    readonly property real vinylOffset: Math.round(root.coverSize * 0.5)
    readonly property real topHeight: root.coverSize + Tokens.spacing.extraLarge * root.scaleOffset

    readonly property var playerStream: Audio.appStreams ? Players.playerStream(root.player, Audio) : null
    readonly property real currentVolume: (root.playerStream && root.playerStream.audio) ? root.playerStream.audio.volume : (root.playerStream ? Audio.getAppVolume(root.playerStream) : Audio.volume)

    function setVolumeLevel(v: real): void {
        Players.setPlayerVolume(root.player, root.playerStream, Audio, v);
    }

    width: 640 * root.scaleOffset
    height: 400 * root.scaleOffset

    Item {
        id: ambientCard

        anchors.fill: parent

        layer.enabled: root.visible
        layer.effect: Mask {
            maskSource: ambientMask

            Rectangle {
                id: ambientMask

                layer.enabled: root.visible
                visible: false
                implicitWidth: ambientCard.width
                implicitHeight: ambientCard.height
                radius: Tokens.rounding.large * root.scaleOffset
            }
        }

        AmbientGlow {
            anchors.fill: parent
            source: root.artUrl
            active: root.visible && Config.dashboard.ambientColor && !Colours.light
            glowOpacity: Config.dashboard.ambientOpacity
            useFallback: false
            radius: Tokens.rounding.large * root.scaleOffset
            clip: true
        }

        BackgroundShapes {
            anchors.fill: parent
            player: root.player
        }
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.small * root.scaleOffset
        spacing: Tokens.spacing.small * root.scaleOffset

    Timer {
        running: root.visible && root.isPlaying
        interval: GlobalConfig.dashboard.mediaUpdateInterval
        triggeredOnStart: true
        repeat: true
        onTriggered: root.player?.positionChanged()
    }

    Item {
        id: sourceSelector

        Layout.fillWidth: true
        Layout.preferredHeight: sourceClickArea.implicitHeight
        visible: root.sourceName !== "" || Players.list.length > 0

        CustomMouseArea {
            id: sourceClickArea

            anchors.right: parent.right
            implicitWidth: sourceRow.implicitWidth
            implicitHeight: sourceRow.implicitHeight + Tokens.padding.extraSmall * root.scaleOffset
            cursorShape: Players.list.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
            hoverEnabled: true

            onClicked: {
                if (Players.list.length > 1)
                    sourceMenu.expanded = !sourceMenu.expanded;
            }

            RowLayout {
                id: sourceRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall * root.scaleOffset

                StyledText {
                    id: sourceLabel

                    text: root.sourceName || qsTr("No media")
                    font: Qt.font({
                        family: Tokens.font.label.small.family,
                        pointSize: Tokens.font.label.small.pointSize * root.fontScale,
                        weight: Tokens.font.label.small.weight
                    })
                    color: sourceClickArea.containsMouse && Players.list.length > 1 ? Colours.palette.m3primary : Colours.palette.m3outline
                    elide: Text.ElideRight
                }

                MaterialIcon {
                    id: sourceExpandIcon

                    visible: Players.list.length > 1
                    text: "expand_more"
                    fontStyle: Tokens.font.icon.builders.small.scale(root.fontScale).build()
                    color: sourceClickArea.containsMouse ? Colours.palette.m3primary : Colours.palette.m3outline
                    rotation: sourceMenu.expanded ? 180 : 0

                    Behavior on rotation {
                        Anim {}
                    }
                }
            }
        }

        Menu {
            id: sourceMenu

            attachTo: sourceSelector
            attachSideY: Menu.Bottom
            thisSideY: Menu.Top
            attachSideX: Menu.Right
            thisSideX: Menu.Right
            marginY: Tokens.spacing.extraSmall * root.scaleOffset

            items: playerList.instances
            onItemSelected: item => Players.manualActive = (item as PlayerItem).modelData
        }

        Variants {
            id: playerList

            model: Players.list

            PlayerItem {}
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: root.topHeight
        spacing: Tokens.spacing.large * root.scaleOffset

        ColumnLayout {
            Layout.alignment: Qt.AlignTop
            spacing: Tokens.spacing.small * root.scaleOffset

            MediaVinylCover {
                id: coverStage

                Layout.alignment: Qt.AlignHCenter
                scaleOffset: root.scaleOffset
                available: root.available
                isPlaying: root.isPlaying
                artUrl: root.artUrl
                coverSize: root.coverSize
            }

            StyledText {
                Layout.preferredWidth: root.coverSize
                Layout.maximumWidth: root.coverSize
                Layout.alignment: Qt.AlignLeft
                horizontalAlignment: Text.AlignHCenter
                text: root.trackTitle
                font: Qt.font({
                    family: Tokens.font.title.small.family,
                    pointSize: Tokens.font.title.small.pointSize * root.fontScale,
                    weight: Tokens.font.title.small.weight
                })
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
                animate: true
            }

            StyledText {
                Layout.preferredWidth: root.coverSize
                Layout.maximumWidth: root.coverSize
                Layout.alignment: Qt.AlignLeft
                horizontalAlignment: Text.AlignHCenter
                text: root.trackSubtitle
                font: Qt.font({
                    family: Tokens.font.body.small.family,
                    pointSize: Tokens.font.body.small.pointSize * root.fontScale,
                    weight: Tokens.font.body.small.weight
                })
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideRight
                animate: true
            }
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Colours.tPalette.m3surfaceContainerHigh
            radius: Tokens.rounding.large * root.scaleOffset

            LyricList {
                player: root.player
                scaleOffset: root.scaleOffset
                fontScale: root.fontScale
                anchors.fill: parent
                anchors.margins: Tokens.padding.medium * root.scaleOffset
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall * root.scaleOffset

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small * root.scaleOffset

            StyledText {
                id: positionLabel

                Layout.preferredWidth: timeMetrics.width
                text: Units.formatDuration(root.player?.position ?? -1)
                color: Colours.palette.m3onSurfaceVariant
                font: timeMetrics.font
                horizontalAlignment: Text.AlignHCenter
            }

            TextMetrics {
                id: timeMetrics

                text: Units.formatDuration(Math.max(root.player?.position ?? 0, root.player?.length ?? 0)).replace(/[1-9]/g, "0")
                font: Qt.font({
                    family: Tokens.font.label.medium.family,
                    pointSize: Tokens.font.label.medium.pointSize * root.fontScale,
                    weight: Tokens.font.label.medium.weight
                })
            }

            StyledSlider {
                id: seekBar

                Layout.fillWidth: true
                value: root.progress
                enabled: root.player?.canSeek ?? false
                wavy: true
                animateWave: root.isPlaying
                waveFrequency: 5
                waveDuration: 2000
                interactionOnMove: false
                onInteraction: value => {
                    if (root.player?.canSeek && root.player?.positionSupported)
                        root.player.position = value * root.player.length;
                }
            }

            StyledText {
                id: lengthLabel

                Layout.preferredWidth: timeMetrics.width
                text: Units.formatDuration(root.player?.length ?? -1)
                color: Colours.palette.m3onSurfaceVariant
                font: timeMetrics.font
                horizontalAlignment: Text.AlignHCenter
            }
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small * root.scaleOffset

            IconButton {
                type: IconButton.Text
                icon: "shuffle"
                isRound: true
                shapeMorph: true
                checked: root.player?.shuffle ?? false
                font: Tokens.font.icon.builders.medium.scale(root.fontScale).build()
                disabled: !root.player?.shuffleSupported
                accessibleName: qsTr("Shuffle")
                onClicked: {
                    if (root.player)
                        root.player.shuffle = !root.player.shuffle;
                }
            }

            IconButton {
                type: IconButton.Text
                icon: "skip_previous"
                isRound: true
                shapeMorph: true
                font: Tokens.font.icon.builders.large.scale(root.fontScale).build()
                disabled: !root.player?.canGoPrevious
                accessibleName: qsTr("Previous")
                onClicked: root.player?.previous()
            }

            IconButton {
                type: IconButton.Filled
                icon: root.isPlaying ? "pause" : "play_arrow"
                animateIcon: true
                isRound: true
                shapeMorph: true
                font: Tokens.font.icon.builders.large.scale(root.fontScale).build()
                disabled: !root.player?.canTogglePlaying
                accessibleName: root.isPlaying ? qsTr("Pause") : qsTr("Play")
                onClicked: root.player?.togglePlaying()
            }

            IconButton {
                type: IconButton.Text
                icon: "skip_next"
                isRound: true
                shapeMorph: true
                font: Tokens.font.icon.builders.large.scale(root.fontScale).build()
                disabled: !root.player?.canGoNext
                accessibleName: qsTr("Next")
                onClicked: root.player?.next()
            }

            IconButton {
                type: IconButton.Text
                icon: root.player?.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                isRound: true
                shapeMorph: true
                checked: root.player?.loopState === MprisLoopState.Track || root.player?.loopState === MprisLoopState.Playlist
                font: Tokens.font.icon.builders.medium.scale(root.fontScale).build()
                disabled: !root.player?.loopSupported
                accessibleName: qsTr("Repeat")
                onClicked: {
                    if (!root.player)
                        return;
                    const state = root.player.loopState;
                    if (state === MprisLoopState.None)
                        root.player.loopState = MprisLoopState.Track;
                    else if (state === MprisLoopState.Track)
                        root.player.loopState = MprisLoopState.Playlist;
                    else
                        root.player.loopState = MprisLoopState.None;
                }
            }
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const step = GlobalConfig.services.audioIncrement || 0.05;
            if (event.angleDelta.y > 0)
                root.setVolumeLevel(root.currentVolume + step);
            else if (event.angleDelta.y < 0)
                root.setVolumeLevel(root.currentVolume - step);
        }
    }
    }

    component PlayerItem: MenuItem {
        required property MprisPlayer modelData

        icon: modelData === Players.active ? "check" : ""
        text: Players.getIdentity(modelData)
        activeIcon: "animated_images"
    }
}
