pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia

Item {
    id: root

    property url source
    property int fillMode: VideoOutput.PreserveAspectFit
    property real playbackRate: 1.0
    property bool paused: false
    readonly property alias playing: player.playing

    onPausedChanged: {
        if (player.source.toString() === "")
            return;
        if (root.paused)
            player.pause();
        else
            player.play();
    }

    VideoOutput {
        id: videoOut

        anchors.fill: parent
        fillMode: root.fillMode
    }

    MediaPlayer {
        id: player

        source: root.source
        videoOutput: videoOut
        autoPlay: !root.paused
        loops: MediaPlayer.Infinite
        playbackRate: root.playbackRate
    }
}
