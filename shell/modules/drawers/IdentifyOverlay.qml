import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    Config.screen: screen.name
    readonly property bool shown: Displays.identifyTarget === root.screen.name

    visible: root.shown
    opacity: root.shown ? 1 : 0
    z: 1000

    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colours.palette.m3scrim, 0.55)
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height) * 0.45
        height: width
        radius: width / 2
        color: Colours.palette.m3primary

        StyledText {
            anchors.centerIn: parent
            text: root.screen.name
            color: Colours.palette.m3onPrimary
            font.family: Tokens.font.family
            font.pixelSize: Math.round(parent.height * 0.14)
        }
    }

    Behavior on opacity {
        NumberAnimation {
            duration: Tokens.anim.durations.normal
        }
    }
}