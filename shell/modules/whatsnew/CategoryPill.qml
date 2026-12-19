pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    required property var info

    readonly property string label: root.info ? root.info.label : ""
    readonly property string icon: root.info ? root.info.icon : "campaign"
    readonly property color containerColour: root.info ? root.info.container : Colours.palette.m3surfaceContainerHighest
    readonly property color contentColour: root.info ? root.info.onContainer : Colours.palette.m3onSurfaceVariant

    implicitWidth: row.implicitWidth + Tokens.padding.small * 2
    implicitHeight: row.implicitHeight + Tokens.padding.extraSmall * 2
    radius: Tokens.rounding.full
    color: root.containerColour
    antialiasing: true

    // The category is part of the parent card's accessible description, so the pill is
    // decorative to assistive tech rather than a second reading of the same label.
    Accessible.role: Accessible.NoRole

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            text: root.icon
            color: root.contentColour
            fill: 1
            fontStyle: Tokens.font.icon.size(Math.max(9, Math.round(Tokens.font.label.small.pointSize * 1.15))).build()
        }

        StyledText {
            text: root.label
            color: root.contentColour
            font: Tokens.font.label.builders.small.weight(Font.DemiBold).capitalisation(Font.AllUppercase).letterSpacing(0.6).build()
        }
    }
}
