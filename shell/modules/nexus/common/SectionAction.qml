pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

StyledText {
    id: root

    signal clicked

    color: Colours.palette.m3primary
    font: Tokens.font.label.medium
    opacity: hover.pressed ? 0.6 : hover.containsMouse ? 0.85 : 1

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.bottom
        height: 1
        color: root.color
        visible: hover.containsMouse
    }

    MouseArea {
        id: hover

        anchors.fill: parent
        anchors.margins: -Tokens.padding.small
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    Behavior on opacity {
        Anim {}
    }
}
