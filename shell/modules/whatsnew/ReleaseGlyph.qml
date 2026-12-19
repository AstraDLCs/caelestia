pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    property var info: null
    property string icon: "new_releases"
    property bool wide: true

    Accessible.role: Accessible.NoRole
    implicitWidth: 220
    implicitHeight: root.wide ? 236 : 168

    StyledClippingRect {
        id: glyphSurface

        anchors.fill: parent
        radius: Tokens.rounding.extraLarge
        color: root.info ? root.info.container : Colours.palette.m3primaryContainer

        StyledRect {
            width: parent.width * 0.72
            height: width
            x: -width * 0.35
            y: -height * 0.4
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3primary, 0.24)
        }

        StyledRect {
            width: parent.width * 0.56
            height: width
            x: parent.width - width * 0.68
            y: parent.height - height * 0.5
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3tertiary, 0.22)
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: root.icon
            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
            fontStyle: Tokens.font.icon.size(root.wide ? 92 : 68).weight(Font.Medium).build()
            fill: 1
            opacity: 0.92
            rotation: -7
        }

        MaterialIcon {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: 24
            anchors.topMargin: 22
            text: "auto_awesome"
            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
            fontStyle: Tokens.font.icon.size(22).build()
            fill: 1
            opacity: 0.75
        }

        MaterialIcon {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 28
            anchors.bottomMargin: 24
            text: "auto_awesome"
            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
            fontStyle: Tokens.font.icon.size(14).build()
            fill: 1
            opacity: 0.6
        }
    }
}
