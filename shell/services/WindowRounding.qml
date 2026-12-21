pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.services

/// Keeps the KDE-Rounded-Corners effect in step with the applied palette and the
/// appearance config. The shell owns the effect's kwinrc settings and Darkly's
/// corner mask so a scheme change or toggle is applied without a relogin.
Singleton {
    id: root

    readonly property var appearance: GlobalConfig.appearance
    readonly property var windowCorners: root.appearance.windowCorners
    readonly property bool available: WindowRoundingBridge.available
    readonly property bool loaded: WindowRoundingBridge.loaded
    readonly property bool failed: WindowRoundingBridge.failed
    readonly property bool wanted: root.appearance.windowRounding && root.available
    readonly property int radius: Math.max(0, Math.round(GlobalConfig.appearance.rounding.largeIncreased))
    readonly property color activeOutline: Colours.current.m3primary
    readonly property color inactiveOutline: Colours.current.m3outlineVariant
    readonly property var effectOptions: ({
            roundMaximize: root.windowCorners.roundMaximize,
            outlineMaximize: root.windowCorners.outlineMaximize,
            roundTile: root.windowCorners.roundTile,
            outlineTile: root.windowCorners.outlineTile,
            roundFullScreen: root.windowCorners.roundFullScreen,
            outlineFullScreen: root.windowCorners.outlineFullScreen,
            nativeShadows: root.windowCorners.nativeShadows,
            outlineThickness: root.windowCorners.outlineThickness,
            inactiveOutlineThickness: root.windowCorners.inactiveOutlineThickness,
            activeOutlineAlpha: root.windowCorners.activeOutlineAlpha,
            inactiveOutlineAlpha: root.windowCorners.inactiveOutlineAlpha
        })

    function apply(): void {
        if (!Colours.schemeLoaded)
            return;
        WindowRoundingBridge.apply(root.wanted, root.radius, root.activeOutline, root.inactiveOutline, root.effectOptions);
    }

    function scheduleApply(): void {
        applyTimer.restart();
    }

    onWantedChanged: scheduleApply()
    onRadiusChanged: scheduleApply()
    onEffectOptionsChanged: scheduleApply()

    Component.onCompleted: if (Colours.schemeLoaded) apply()

    Timer {
        id: applyTimer

        interval: 120
        repeat: false
        onTriggered: root.apply()
    }

    Connections {
        function onSchemeApplied(): void {
            root.scheduleApply();
        }

        function onSchemeLoadedChanged(): void {
            if (Colours.schemeLoaded)
                root.scheduleApply();
        }

        target: Colours
    }

    Connections {
        function onAvailabilityChanged(): void {
            root.scheduleApply();
        }

        target: WindowRoundingBridge
    }
}
