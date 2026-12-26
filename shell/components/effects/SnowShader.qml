pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Components
import qs.services

Item {
    id: root

    property bool active: true
    property real baseSpeed: 124
    property real windSpeed: 27
    property real density: 0.35
    property real sizeScale: 0.65
    property real opacityScale: 0.9
    property real edgeSoftness: 0.0
    property color tint: "white"
    property int fadeDuration: Tokens.anim.enabled ? 450 : 0

    opacity: root.active ? 1 : 0
    visible: root.opacity > 0

    Behavior on opacity {
        NumberAnimation {
            duration: root.fadeDuration
            easing.type: Easing.InOutQuad
        }
    }

    Loader {
        anchors.fill: parent
        active: (root.active || root.opacity > 0) && root.width > 0 && root.height > 0

        sourceComponent: Item {
            id: shaderHost

            property real time: 0

            NumberAnimation on time {
                from: 0
                to: 3600
                duration: 3600000
                loops: Animation.Infinite
                running: (root.active || root.opacity > 0) && Tokens.anim.enabled
            }

            ShaderEffect {
                property vector2d resolution: Qt.vector2d(width, height)
                property real time: shaderHost.time
                property real baseSpeed: root.baseSpeed
                property real windSpeed: root.windSpeed
                property real density: root.density
                property real sizeScale: root.sizeScale
                property real opacityScale: root.opacityScale
                property real edgeSoftness: root.edgeSoftness
                property color tint: root.tint

                anchors.fill: parent
                fragmentShader: "qrc:/shaders/musicsnow.frag.qsb"
            }
        }
    }
}
