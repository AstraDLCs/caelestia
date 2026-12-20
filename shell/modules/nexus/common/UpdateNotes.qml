pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

Item {
    id: root

    required property string title
    required property string body
    property string url: ""
    property string linkLabel: qsTr("Release page")

    readonly property bool hasLink: root.url !== ""

    visible: root.body !== "" || root.hasLink
    implicitHeight: visible ? card.implicitHeight : 0

    ConnectedRect {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        first: true
        last: true
        implicitHeight: content.implicitHeight + Tokens.padding.medium * 2

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font: Tokens.font.label.medium
                color: Colours.palette.m3onSurface
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.body
                font: NexusStyle.secondaryFont
                color: Colours.palette.m3onSurfaceVariant
                wrapMode: Text.Wrap
            }

            TextButton {
                visible: root.hasLink
                text: root.linkLabel
                type: TextButton.Text
                font: NexusStyle.secondaryFont
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                onClicked: Qt.openUrlExternally(root.url)
            }
        }
    }
}
