pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property DrawerVisibilities visibilities
    required property bool sidebarOrSessionVisible
    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    readonly property bool shouldBeActive: visibilities.osd && Config.osd.enabled && !(visibilities.utilities && Config.utilities.enabled) && !visibilities.overview && (Config.osd.showInFullscreen || !Kwin.hasFullscreenOn(root.screen?.name ?? ""))
    readonly property bool active: shouldBeActive || offsetScale < 0.99
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0
    property real volume
    property bool muted
    property real sourceVolume
    property bool sourceMuted
    property real brightness
    property bool readingsSettled: false

    function show(): void {
        if (GlobalConfig.osd.style === "default") {
            if (!GlobalConfig.osd.showInFullscreen && root.screen && Kwin.hasFullscreenOn(root.screen.name))
                return;
            visibilities.osd = true;
            timer.restart();
        }
    }

    function refreshBrightness(): void {
        root.brightness = root.monitor?.effectiveBrightness ?? 0;
    }

    function reportChange(): void {
        root.volume = Audio.volume;
        root.muted = Audio.muted;
        root.sourceVolume = Audio.sourceVolume;
        root.sourceMuted = Audio.sourceMuted;
        root.refreshBrightness();

        if (root.readingsSettled)
            root.show();
        else
            settleTimer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        refreshBrightness();
    }
    visible: offsetScale < 1
    anchors.leftMargin: Config.bar.position === "right" ? (-implicitWidth - 5 - sidebarOffset) * offsetScale : 0
    anchors.rightMargin: Config.bar.position !== "right" ? (-implicitWidth - 5 - sidebarOffset) * offsetScale : 0
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }
    Connections {
        function onMutedChanged(): void {
            root.reportChange();
        }
        function onVolumeChanged(): void {
            root.reportChange();
        }
        function onSourceMutedChanged(): void {
            root.reportChange();
        }
        function onSourceVolumeChanged(): void {
            root.reportChange();
        }

        target: Audio
    }
    Connections {
        function onBrightnessChanged(): void {
            root.reportChange();
        }

        function onDimmingChanged(): void {
            root.refreshBrightness();
        }

        target: root.monitor
    }
    Timer {
        id: settleTimer

        interval: 1000
        onTriggered: root.readingsSettled = true
    }
    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.visibilities.osd = false;
        }
    }
    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        asynchronous: true
        active: root.shouldBeActive || root.visible
        sourceComponent: Content {
            monitor: root.monitor
            visibilities: root.visibilities
            volume: root.volume
            muted: root.muted
            sourceVolume: root.sourceVolume
            sourceMuted: root.sourceMuted
            brightness: root.brightness
        }
    }
}
