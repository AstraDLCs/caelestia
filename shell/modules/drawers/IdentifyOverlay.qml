pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

Variants {
    model: Screens.screens

    StyledWindow {
        id: win

        required property ShellScreen modelData
        readonly property bool shown: Displays.identifyTarget !== "" && Displays.identifyTarget === win.modelData?.name

        screen: win.modelData
        name: "identify-overlay"
        WlrLayershell.namespace: "overlay"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        visible: win.shown
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Colours.palette.m3scrim, 0.55)
        }

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.45
            height: width
            radius: Tokens.rounding.full
            color: Colours.palette.m3primary

            StyledText {
                anchors.centerIn: parent
                text: win.modelData.name
                color: Colours.palette.m3onPrimary
                font: Tokens.font.headline.large
            }
        }
    }
}