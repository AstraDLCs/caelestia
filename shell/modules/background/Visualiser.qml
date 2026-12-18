pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Components
import Caelestia.Services
import qs.components
import qs.services
import "MusicScene.js" as MusicScene

Item {
    id: root

    required property ShellScreen screen
    readonly property bool circularModeActive: MusicScene.replacesBottomBars(
        Config.background.visualiser.immersiveMusic,
        Config.background.visualiser.vinylRecord,
        Players.active?.isPlaying ?? false,
        MusicScene.hasMediaShape(DesktopLayout.widgets, DesktopLayout.positions, Screens.screens, root.screen?.name ?? ""))
    readonly property bool windowHidesVisualiser: Kwin.windowHidesDesktopWidgets(root.screen ? root.screen.name : "", Config.background.visualiser.hideOnAllMonitors)
    readonly property bool shouldBeActive: Config.background.visualiser.enabled && !circularModeActive && !Audio.muted && !(GameMode.enabled && GlobalConfig.utilities.gameMode.disableVisualizer) && (!Config.background.visualiser.autoHide || !windowHidesVisualiser)
    readonly property bool audioPresent: Audio.appStreams.length > 0 || (Players.active?.isPlaying ?? false)
    property real offset: shouldBeActive ? 0 : screen.height * 0.2
    readonly property var barWrapper: {
        let name = root.screen ? root.screen.name : undefined;
        let bar = name ? Visibilities.bars.get(name) : undefined;
        return bar;
    }
    readonly property int barExclusiveZone: barWrapper ? barWrapper.visualThickness : 0
    readonly property real fallbackMargin: Tokens.padding.large + Tokens.spacing.small

    opacity: shouldBeActive ? 1 : 0

    Item {
        id: wrapper

        anchors.fill: parent
        layer.enabled: root.opacity > 0 && root.opacity < 1

        Loader {
            asynchronous: true
            anchors.fill: parent
            anchors.topMargin: root.offset
            anchors.bottomMargin: -root.offset
            active: root.opacity > 0 && root.audioPresent
            sourceComponent: Item {
                ServiceRef {
                    service: Audio.cava
                }
                VisualiserBars {
                    id: bars

                    anchors.fill: parent
                    anchors.margins: Config.border.thickness
                    anchors.leftMargin: Config.bar.position === "left" ? (root.barExclusiveZone + root.fallbackMargin) : root.fallbackMargin
                    anchors.rightMargin: Config.bar.position === "right" ? (root.barExclusiveZone + root.fallbackMargin) : root.fallbackMargin
                    anchors.topMargin: Config.bar.position === "top" ? root.barExclusiveZone : Config.border.thickness
                    anchors.bottomMargin: Config.bar.position === "bottom" ? root.barExclusiveZone : Config.border.thickness
                    values: Audio.cava?.values ?? []
                    sideWidth: Math.max(0, Math.min(0.5, (1 - Config.background.visualiser.centerGap) / 2))
                    primaryColor: Qt.alpha(Colours.palette.m3primary, 0.7)
                    secondaryColor: Qt.alpha(Colours.palette.m3inversePrimary, 0.7)
                    rounding: Tokens.rounding.medium
                    spacing: Tokens.spacing.extraSmall
                    animationDuration: Tokens.anim.durations.expressiveDefaultEffects

                    Behavior on anchors.leftMargin {
                        Anim {}
                    }
                    Behavior on anchors.rightMargin {
                        Anim {}
                    }
                    Behavior on anchors.topMargin {
                        Anim {}
                    }
                    Behavior on anchors.bottomMargin {
                        Anim {}
                    }
                }
                FrameAnimation {
                    running: root.opacity > 0 && !bars.settled && (Audio.cava?.values?.length ?? 0) > 0 && Tokens.anim.enabled
                    onTriggered: bars.advance(frameTime)
                }
            }
        }
    }
    Behavior on offset {
        Anim {}
    }
    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
