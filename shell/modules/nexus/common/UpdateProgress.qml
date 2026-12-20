pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus.common

Item {
    id: root

    required property var stages
    property string sentence: ""
    property real fraction: 0
    property string accessibleText: ""

    readonly property var stageLabels: ({
        download: qsTr("Download"),
        install: qsTr("Install"),
        restart: qsTr("Restart")
    })
    readonly property var stateIcons: ({
        done: "check_circle",
        active: "progress_activity",
        failed: "error",
        skipped: "remove"
    })
    readonly property var stateColours: ({
        done: Colours.palette.m3primary,
        active: Colours.palette.m3primary,
        failed: Colours.palette.m3error
    })

    function labelFor(key): string {
        return root.stageLabels[key] || qsTr("Restart");
    }

    function iconFor(state): string {
        return root.stateIcons[state] || "radio_button_unchecked";
    }

    function colourFor(state): color {
        return root.stateColours[state] || Colours.palette.m3outline;
    }

    implicitHeight: column.implicitHeight

    ColumnLayout {
        id: column

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Tokens.spacing.extraSmall

        StyledText {
            Layout.fillWidth: true
            visible: text !== ""
            text: root.sentence
            font: NexusStyle.secondaryFont
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Repeater {
                model: root.stages

                delegate: RowLayout {
                    required property var modelData

                    spacing: Tokens.spacing.extraSmall

                    MaterialIcon {
                        fontStyle: Tokens.font.icon.small
                        text: root.iconFor(modelData.state)
                        color: root.colourFor(modelData.state)
                    }

                    StyledText {
                        text: root.labelFor(modelData.key)
                        font: NexusStyle.secondaryFont
                        color: root.colourFor(modelData.state)
                    }
                }
            }

            Item {
                Layout.fillWidth: true
            }
        }

        StyledRect {
            Layout.fillWidth: true
            implicitHeight: Tokens.padding.small
            visible: root.fraction > 0
            radius: Tokens.rounding.full
            color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)

            Accessible.role: Accessible.ProgressBar
            Accessible.name: root.accessibleText

            StyledRect {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * Math.max(0, Math.min(1, root.fraction))
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary

                Behavior on width {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }
}
