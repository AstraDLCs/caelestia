pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Components
import Caelestia.Services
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

    visible: running

    Loader {
        anchors.fill: parent
        active: root.running && root.width > 0 && root.height > 0

        sourceComponent: Item {
            id: shaderHost

            property real time: 0

            ServiceRef {
                service: Audio.cava
            }

            NumberAnimation on time {
                from: 0
                to: 3600
                duration: 3600000
                loops: Animation.Infinite
                running: root.running && shaderHost.visible
            }

            ShaderEffect {
                property vector2d resolution: Qt.vector2d(width, height)
                property real time: shaderHost.time
                property real bass: root.bass
                property real baseSpeed: root.baseSpeed
                property real windSpeed: root.windSpeed
                property real density: Math.min(1, 0.42 + root.bass * 0.58)

                anchors.fill: parent
                fragmentShader: "qrc:/shaders/musicsnow.frag.qsb"
            }
        }
    }
}
