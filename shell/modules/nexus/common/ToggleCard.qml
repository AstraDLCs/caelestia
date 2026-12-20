pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    required property string title
    required property string subtitle
    required property bool active

    property string icon
    property Component leading

    default property alias trailing: cardRow.data

    signal toggled

    Layout.fillWidth: true
    implicitHeight: cardRow.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.large
    color: root.active ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
    border.width: root.active ? 2 : 1
    border.color: root.active ? Colours.palette.m3secondary : Colours.palette.m3surfaceVariant

    StateLayer {
        radius: root.radius
        onClicked: root.toggled()
    }

    RowLayout {
        id: cardRow

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.large

        Loader {
            Layout.preferredWidth: Tokens.sizes.launcher.itemHeight
            Layout.preferredHeight: Tokens.sizes.launcher.itemHeight
            sourceComponent: root.leading ?? defaultIconBadge
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font: Tokens.font.title.small
                color: root.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
            }

            StyledText {
                Layout.fillWidth: true
                text: root.subtitle
                font: Tokens.font.body.medium
                color: root.active ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
            }
        }

        MaterialIcon {
            Layout.alignment: Qt.AlignVCenter
            visible: root.active
            text: "check"
            color: Colours.palette.m3onSecondaryContainer
            fontStyle: Tokens.font.icon.large
        }
    }

    Behavior on color {
        CAnim {}
    }

    Component {
        id: defaultIconBadge

        StyledRect {
            radius: Tokens.rounding.full
            color: root.active ? Colours.palette.m3secondary : Colours.palette.m3surfaceContainerHigh

            MaterialIcon {
                anchors.centerIn: parent
                text: root.icon
                fontStyle: Tokens.font.icon.large
                color: root.active ? Colours.palette.m3onSecondary : Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
