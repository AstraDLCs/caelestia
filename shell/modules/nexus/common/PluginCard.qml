pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    property string title: ""
    property string version: ""
    property string description: ""
    property string author: ""
    property bool official: false
    property string iconText: "extension"
    property string iconUrl: ""
    property string meta: ""
    property var capabilities: []
    property bool fullAccess: false
    property bool busy: false
    property bool blocked: false

    readonly property var provenance: PluginWords.mark(root.official)
    readonly property var shownCapabilities: (root.capabilities || []).slice(0, 2)
    readonly property int overflow: Math.max(0, (root.capabilities || []).length - root.shownCapabilities.length)

    signal activated
    signal installRequested

    implicitHeight: content.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.large
    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)

    activeFocusOnTab: true

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.activated();
            event.accepted = true;
        }
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: root.title
    Accessible.description: [
        root.provenance.text,
        root.author !== "" ? qsTr("by %1").arg(root.author) : "",
        root.version !== "" ? qsTr("version %1").arg(root.version) : "",
        root.fullAccess ? qsTr("Full access") : root.shownCapabilities.map(capability => PluginWords.capability(capability)).join(", ")
    ].filter(part => part !== "").join(", ")

    StateLayer {
        anchors.fill: parent
        onClicked: root.activated()
    }

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            PluginIcon {
                Layout.alignment: Qt.AlignTop
                size: 48
                radius: Tokens.rounding.large
                iconUrl: root.iconUrl
                iconText: root.iconText
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: root.title
                        font: Tokens.font.title.small
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    Badge {
                        Layout.alignment: Qt.AlignVCenter
                        text: root.provenance.text
                        icon: root.provenance.icon
                        prominent: root.provenance.prominent
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.author !== ""
                    text: qsTr("by %1").arg(root.author)
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.description !== ""
            text: root.description
            font: NexusStyle.secondaryFont
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        Flow {
            Layout.fillWidth: true
            visible: root.fullAccess || root.shownCapabilities.length > 0
            spacing: Tokens.spacing.extraSmall

            StyledRect {
                visible: root.fullAccess
                width: implicitWidth
                height: implicitHeight
                implicitWidth: fullAccessLabel.implicitWidth + Tokens.padding.small * 2
                implicitHeight: fullAccessLabel.implicitHeight + Tokens.padding.extraSmall
                radius: Tokens.rounding.small
                color: Qt.alpha(Colours.palette.m3tertiary, 0.22)

                StyledText {
                    id: fullAccessLabel

                    anchors.centerIn: parent
                    text: qsTr("Full access")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3tertiary
                }
            }

            Repeater {
                model: root.fullAccess ? [] : root.shownCapabilities

                delegate: StyledRect {
                    id: capabilityChip

                    required property string modelData

                    width: implicitWidth
                    height: implicitHeight
                    implicitWidth: capabilityLabel.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: capabilityLabel.implicitHeight + Tokens.padding.extraSmall
                    radius: Tokens.rounding.small
                    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 3)

                    StyledText {
                        id: capabilityLabel

                        anchors.centerIn: parent
                        text: PluginWords.capability(capabilityChip.modelData)
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }

            StyledRect {
                visible: root.overflow > 0
                width: implicitWidth
                height: implicitHeight
                implicitWidth: overflowLabel.implicitWidth + Tokens.padding.small * 2
                implicitHeight: overflowLabel.implicitHeight + Tokens.padding.extraSmall
                radius: Tokens.rounding.small
                color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 3)

                StyledText {
                    id: overflowLabel

                    anchors.centerIn: parent
                    text: qsTr("+%1").arg(root.overflow)
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                visible: root.meta !== ""
                text: root.meta
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
                elide: Text.ElideRight
            }

            TextButton {
                Layout.alignment: Qt.AlignVCenter
                text: root.busy ? qsTr("Installing…") : qsTr("Install")
                type: TextButton.Tonal
                enabled: !root.busy && !root.blocked
                onClicked: root.installRequested()
            }
        }
    }
}
