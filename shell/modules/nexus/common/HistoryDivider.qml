pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus.common

Item {
    id: root

    required property string label

    implicitHeight: 42

    Accessible.role: Accessible.StaticText
    Accessible.name: qsTr("Your build, %1").arg(root.label)

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: 1
        color: Colours.palette.m3outlineVariant
        opacity: 0.7
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.small
        anchors.rightMargin: Tokens.padding.small
        spacing: Tokens.spacing.small

        Item {
            Layout.fillWidth: true
        }

        StyledText {
            text: qsTr("Your build · %1").arg(root.label)
            font: Tokens.font.label.small
            color: Colours.palette.m3primary
        }

        Item {
            Layout.fillWidth: true
        }
    }
}
