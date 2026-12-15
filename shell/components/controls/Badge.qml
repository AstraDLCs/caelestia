pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    property alias text: badgeLabel.text
    property string icon: ""
    property bool prominent: false
    // For a badge that reports something wrong rather than something notable.
    property bool error: false

    readonly property color background: root.error ? Colours.palette.m3errorContainer : (root.prominent ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer)
    readonly property color foreground: root.error ? Colours.palette.m3onErrorContainer : (root.prominent ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer)

    implicitWidth: badgeRow.implicitWidth + Tokens.padding.small * 2
    implicitHeight: badgeRow.implicitHeight + Tokens.padding.extraSmall
    radius: Tokens.rounding.full
    color: root.background

    RowLayout {
        id: badgeRow

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            visible: text.length > 0
            text: root.icon
            color: root.foreground
            fontStyle: Tokens.font.icon.small
        }

        StyledText {
            id: badgeLabel

            color: root.foreground
            font: Tokens.font.label.small
        }
    }
}
