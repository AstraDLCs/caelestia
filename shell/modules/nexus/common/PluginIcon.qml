pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// A plugin's icon: the picture the manifest names, or the ligature that stands in for it while
// there is none, while it loads, or when it cannot be read. Every place a plugin is shown uses
// this, so the fallback is decided once.
StyledClippingRect {
    id: root

    property string iconUrl: ""
    property string iconText: "extension"
    property int size: 40
    property real radius: Tokens.rounding.full
    property var glyphStyle: Tokens.font.icon.builders.medium.weight(Font.Medium).build()

    implicitWidth: root.size
    implicitHeight: root.size
    color: Colours.palette.m3secondaryContainer

    AnimatedImage {
        id: iconImage

        anchors.fill: parent
        source: root.iconUrl
        visible: root.iconUrl !== ""
        fillMode: Image.PreserveAspectCrop
        playing: true
    }

    MaterialIcon {
        anchors.centerIn: parent
        text: root.iconText
        color: Colours.palette.m3onSecondaryContainer
        fontStyle: root.glyphStyle
        fill: 1
        visible: root.iconUrl === "" || iconImage.status !== Image.Ready
    }
}
