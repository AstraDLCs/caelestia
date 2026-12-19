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
    readonly property bool available: WindowRoundingBridge.available
    readonly property bool loaded: WindowRoundingBridge.loaded
    readonly property bool wanted: root.appearance.windowRounding && root.available
    readonly property bool failed: root.wanted && !root.loaded && root.appliedSignature.length > 0
    readonly property int radius: Math.max(0, Math.round(GlobalConfig.appearance.rounding.largeIncreased))
    readonly property color activeOutline: Colours.current.m3primary
    readonly property color inactiveOutline: Colours.current.m3outlineVariant

    property string appliedSignature: ""

    function signature(): string {
        return [root.wanted, root.radius, String(root.activeOutline), String(root.inactiveOutline)].join("|");
    }

    function apply(force: bool): void {
        if (!Colours.schemeLoaded)
            return;

        const sig = signature();
        if (!force && sig === root.appliedSignature)
            return;

        root.appliedSignature = sig;
        WindowRoundingBridge.apply(root.wanted, root.radius, root.activeOutline, root.inactiveOutline);
    }

    function scheduleApply(): void {
        applyTimer.restart();
    }

    onWantedChanged: scheduleApply()
    onRadiusChanged: scheduleApply()

    Component.onCompleted: if (Colours.schemeLoaded) apply(true)

    Timer {
        id: applyTimer

        interval: 120
        repeat: false
        onTriggered: root.apply(false)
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
