import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.services

Item {
    id: root

    property string path
    property var screen
    property bool isFirstInstance: false

    // How long to keep the media player around after pausing before releasing it.
    property int unloadDelay: 10000
    readonly property real minPlaybackRate: 0.1
    readonly property bool ready: root.videoReady
    property bool videoReady: false
    property bool wantPlaying: false
    property bool loading: false
    property real resumePosition: 0

    property alias playing: mediaPlayer.playing
    property alias fillMode: videoOutput.fillMode
    property alias playbackState: mediaPlayer.playbackState

    function loadSource(): void {
        if (!root.path)
            return;
        root.loading = true;
        mediaPlayer.source = root.path;
    }

    function easeTo(rate: real): void {
        if (!rateAnim.running && Math.abs(mediaPlayer.playbackRate - rate) < 0.001)
            return;
        rateAnim.stop();
        rateAnim.from = mediaPlayer.playbackRate;
        rateAnim.to = rate;
        rateAnim.start();
    }

    function resume(): void {
        unloadTimer.stop();
        if (!root.path)
            return;
        if (mediaPlayer.source.toString() === "") {
            root.loadSource();
            return;
        }
        if (root.loading)
            return;
        if (!mediaPlayer.playing)
            mediaPlayer.play();
        root.easeTo(1);
    }

    function pause(): void {
        if (mediaPlayer.source.toString() === "")
            return;
        if (mediaPlayer.playing) {
            if (!rateAnim.running && Math.abs(mediaPlayer.playbackRate - root.minPlaybackRate) < 0.001) {
                mediaPlayer.pause();
                if (!unloadTimer.running)
                    unloadTimer.restart();
            } else {
                root.easeTo(root.minPlaybackRate);
            }
        } else if (!unloadTimer.running) {
            unloadTimer.restart();
        }
    }

    function unload(): void {
        if (root.wantPlaying || mediaPlayer.source.toString() === "")
            return;
        rateAnim.stop();
        root.resumePosition = Math.max(0, mediaPlayer.position);
        root.loading = false;
        mediaPlayer.stop();
        mediaPlayer.source = "";
    }

    function setWantedPlaying(shouldPlay: bool): void {
        if (root.wantPlaying === shouldPlay)
            return;
        root.wantPlaying = shouldPlay;
        if (shouldPlay)
            root.resume();
        else
            root.pause();
    }

    function checkPauseState() {
        if (!root.screen)
            return;

        // A temporary game session must never overwrite the saved pause setting.
        let shouldPause = GameMode.enabled || GlobalConfig.background.videoWallpaperPaused;

        if (!shouldPause) {
            const pauseOnAllDisplays = GlobalConfig.background.videoWallpaperPauseOnAllDisplays;
            const pauseOnFullscreen = GlobalConfig.background.videoWallpaperPauseOnFullscreen;
            const pauseOnTiled = GlobalConfig.background.videoWallpaperPauseOnTiled;

            try {
                const wins = Kwin.windowList || [];
                if (pauseOnAllDisplays) {
                    for (let i = 0; i < wins.length; i++) {
                        if (pauseOnFullscreen && wins[i].fullscreen === true)
                            shouldPause = true;
                        if (pauseOnTiled && !wins[i].floating && !wins[i].fullscreen)
                            shouldPause = true;
                    }
                } else {
                    const screenName = root.screen ? root.screen.name : "";
                    const activeOut = Kwin.activeOutputName || "";
                    if (activeOut === screenName || screenName === "") {
                        for (let i = 0; i < wins.length; i++) {
                            if (pauseOnFullscreen && wins[i].fullscreen === true)
                                shouldPause = true;
                            if (pauseOnTiled && !wins[i].floating && !wins[i].fullscreen)
                                shouldPause = true;
                        }
                    }
                }
            } catch (e) {
            }
        }

        root.setWantedPlaying(!shouldPause);
    }

    function checkMuteState() {
        const muteOnMedia = GlobalConfig.background.videoWallpaperMuteOnMedia;
        const soundEnabled = GlobalConfig.background.videoWallpaperSoundEnabled;
        const isPlaying = Players.active?.isPlaying ?? false;

        if (audioLoader.item) {
            audioLoader.item.muted = !root.isFirstInstance || !soundEnabled || (muteOnMedia && isPlaying);
        }
    }

    Component.onCompleted: {
        isFirstInstance = (VideoWallpaperPlayer.firstInstance === null);
        VideoWallpaperPlayer.firstInstance = root;
        Qt.callLater(checkPauseState);
        Qt.callLater(checkMuteState);
    }

    Component.onDestruction: {
        if (VideoWallpaperPlayer.firstInstance === root) {
            VideoWallpaperPlayer.firstInstance = null;
        }
    }

    onPathChanged: {
        rateAnim.stop();
        unloadTimer.stop();
        root.videoReady = false;
        root.resumePosition = 0;
        root.loading = false;
        if (!root.path) {
            root.wantPlaying = false;
            mediaPlayer.stop();
            mediaPlayer.source = "";
            return;
        }
        root.wantPlaying = true;
        root.loadSource();
    }

    Loader {
        id: audioLoader

        active: GlobalConfig.background.videoWallpaperSoundEnabled

        sourceComponent: AudioOutput {
            id: audioOutputImpl

            muted: !root.isFirstInstance || (GlobalConfig.background.videoWallpaperMuteOnMedia && (Players.active?.isPlaying ?? false))

            Component.onCompleted: {
                mediaPlayer.audioOutput = audioOutputImpl;
            }

            Component.onDestruction: {
                if (mediaPlayer.audioOutput === audioOutputImpl)
                    mediaPlayer.audioOutput = null;
            }
        }
    }

    MediaPlayer {
        id: mediaPlayer

        videoOutput: videoOutput
        loops: MediaPlayer.Infinite
        autoPlay: false
        // audioOutput is wired dynamically by the Loader above so that the
        // PipeWire backend is only initialised when the user has enabled sound.

        onMediaStatusChanged: {
            if (mediaPlayer.mediaStatus !== MediaPlayer.LoadedMedia || !root.loading)
                return;
            root.loading = false;
            root.videoReady = true;
            if (root.resumePosition > 0) {
                mediaPlayer.position = root.resumePosition;
                root.resumePosition = 0;
            }
            if (root.wantPlaying) {
                mediaPlayer.playbackRate = root.minPlaybackRate;
                mediaPlayer.play();
                root.easeTo(1);
            } else {
                mediaPlayer.pause();
                if (!unloadTimer.running)
                    unloadTimer.restart();
            }
        }

        onPlaybackStateChanged: {
            if (mediaPlayer.playbackState === MediaPlayer.PlayingState)
                root.videoReady = true;
        }

        onErrorOccurred: function(error, errorString) {
            if (mediaPlayer.audioOutput !== null) {
                console.warn("[CachingVideo] MediaPlayer error (audio?), retrying video-only:", errorString);
                mediaPlayer.audioOutput = null;
                if (root.path && root.wantPlaying)
                    Qt.callLater(() => mediaPlayer.play());
            }
        }
    }

    VideoOutput {
        id: videoOutput

        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        endOfStreamPolicy: VideoOutput.KeepLastFrame

        Component.onDestruction: {
            mediaPlayer.stop();
        }
    }

    Timer {
        id: unloadTimer

        interval: root.unloadDelay
        repeat: false
        onTriggered: root.unload()
    }

    NumberAnimation {
        id: rateAnim

        target: mediaPlayer
        property: "playbackRate"
        duration: 200

        onFinished: {
            if (root.wantPlaying || Math.abs(rateAnim.to - root.minPlaybackRate) > 0.0001)
                return;
            mediaPlayer.pause();
            if (mediaPlayer.source.toString() !== "" && !unloadTimer.running)
                unloadTimer.restart();
        }
    }

    Timer {
        id: mediaCheckTimer

        interval: 500
        running: GlobalConfig.background.videoWallpaperMuteOnMedia && audioLoader.active
        repeat: true

        onTriggered: checkMuteState()
    }

    Timer {
        id: checkTimer

        interval: 100
        running: true
        repeat: true

        onTriggered: {
            checkPauseState();
            checkMuteState();
        }
    }

    Connections {
        function onVideoWallpaperPausedChanged() {
            checkPauseState();
        }

        function onVideoWallpaperPauseOnAllDisplaysChanged() {
            checkPauseState();
        }

        function onVideoWallpaperPauseOnFullscreenChanged() {
            checkPauseState();
        }

        function onVideoWallpaperPauseOnTiledChanged() {
            checkPauseState();
        }

        function onVideoWallpaperMuteOnMediaChanged() {
            checkMuteState();
        }

        function onVideoWallpaperSoundEnabledChanged() {
            checkMuteState();
        }

        target: GlobalConfig.background
    }
}
