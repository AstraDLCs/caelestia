pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components.effects
import qs.services

Item {
    id: root

    required property ShellScreen screen

    readonly property bool running: (Players.active?.isPlaying ?? false)
        && !Audio.muted && Tokens.anim.enabled
        && !Kwin.windowHidesDesktopWidgets(root.screen ? root.screen.name : "", false)
    readonly property var values: Audio.cava?.values ?? []
    readonly property real bass: values.length > 3 ? Math.min(1, Math.max(0, (values[0] + values[1] + values[2] + values[3]) / 4)) : 0
    readonly property real baseSpeed: 124
    readonly property real windSpeed: 27

    visible: snowShader.visible

    Loader {
        active: root.running
        sourceComponent: ServiceRef {
            service: Audio.cava
        }
    }

    SnowShader {
        id: snowShader

        anchors.fill: parent
        active: root.running
        fadeDuration: Tokens.anim.enabled ? 450 : 0
        baseSpeed: root.baseSpeed
        windSpeed: root.windSpeed
        density: Math.min(1, 0.14 + root.bass * 0.24)
        sizeScale: 0.5 + root.bass * 0.45
        opacityScale: 0.72 + 0.28 * root.bass
        edgeSoftness: 0.0
        tint: Qt.rgba(1, 1, 1, 1)
    }
}
