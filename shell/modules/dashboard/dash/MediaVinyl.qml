pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs.components.widgets
import qs.services

Item {
    id: root

    property MprisPlayer player: Players.active

    readonly property string artUrl: Players.getArtUrl(root.player)
    readonly property bool isPlaying: root.player?.isPlaying ?? false

    VinylDisc {
        anchors.centerIn: parent
        width: Math.min(root.width, root.height)
        height: width
        isPlaying: root.isPlaying
        artUrl: root.artUrl
    }
}
