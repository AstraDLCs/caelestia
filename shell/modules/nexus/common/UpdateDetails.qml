pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

ColumnLayout {
    id: root

    property bool expanded: false

    default property alias content: body.data

    signal toggled

    Layout.fillWidth: true
    spacing: Tokens.spacing.large

    ConnectedRect {
        Layout.fillWidth: true
        implicitHeight: header.implicitHeight + Tokens.padding.medium * 2
        first: true
        last: true

        RowLayout {
            id: header

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Tokens.padding.largeIncreased
            anchors.rightMargin: Tokens.padding.medium
            anchors.topMargin: Tokens.padding.medium
            spacing: Tokens.spacing.small

            MaterialIcon {
                fontStyle: Tokens.font.icon.small
                text: root.expanded ? "expand_less" : "expand_more"
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                text: qsTr("Details")
                font: Tokens.font.label.medium
                color: Colours.palette.m3onSurface
            }

            TextButton {
                text: root.expanded ? qsTr("Hide") : qsTr("Show")
                type: TextButton.Text
                font: NexusStyle.secondaryFont
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                onClicked: root.toggled()
            }
        }

        StateLayer {
            anchors.fill: parent
            radius: Tokens.rounding.extraLarge
            onClicked: root.toggled()
        }
    }

    ColumnLayout {
        id: body

        Layout.fillWidth: true
        visible: root.expanded
        spacing: Tokens.spacing.large
    }
}
