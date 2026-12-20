pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus.common

Item {
    id: root

    required property string text

    implicitHeight: 34

    Accessible.role: Accessible.StaticText
    Accessible.name: root.text

    StyledText {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        font: Tokens.font.label.small
        color: Colours.palette.m3outline
    }
}
