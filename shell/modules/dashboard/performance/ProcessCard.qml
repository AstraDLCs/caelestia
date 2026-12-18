pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.utils

StyledRect {
    id: root

    property int confirmPid: -1

    readonly property bool byMemory: ProcessReader.sortBy === "memory"
    readonly property color accent: byMemory ? Colours.palette.m3tertiary : Colours.palette.m3primary
    readonly property real maxValue: Math.max(byMemory ? ProcessReader.maxMemory : ProcessReader.maxCpu, 1e-6)

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    ServiceRef {
        service: ProcessReader
    }

    Timer {
        id: confirmTimer

        interval: 3000

        onTriggered: root.confirmPid = -1
    }

    TextMetrics {
        id: cpuMetrics

        font: Tokens.font.body.small
        text: "100%"
    }

    TextMetrics {
        id: memMetrics

        font: Tokens.font.body.small
        text: "000.0 MiB"
    }

    StyledText {
        anchors.centerIn: parent
        visible: ProcessReader.empty
        text: qsTr("Collecting data...")
        font: Tokens.font.body.small
        color: Colours.palette.m3outline
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.large
        anchors.rightMargin: Tokens.padding.medium
        anchors.topMargin: Tokens.padding.small
        anchors.bottomMargin: Tokens.padding.small
        spacing: 0

        Repeater {
            model: ProcessReader.model

            RowLayout {
                id: row

                required property int pid
                required property string name
                required property real cpu
                required property real mem
                required property bool own

                readonly property bool confirming: root.confirmPid === pid

                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Tokens.spacing.medium

                StyledText {
                    Layout.fillWidth: true
                    text: row.name
                    elide: Text.ElideRight
                    font: Tokens.font.body.medium
                }

                StyledRect {
                    id: track

                    Layout.preferredWidth: root.width * 0.22
                    implicitHeight: Tokens.padding.small
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3secondaryContainer

                    StyledRect {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        implicitWidth: Math.max(parent.height, parent.width * (root.byMemory ? row.mem : row.cpu) / root.maxValue)
                        radius: parent.radius
                        color: root.accent

                        Behavior on implicitWidth {
                            Anim {}
                        }
                    }
                }

                StyledText {
                    Layout.preferredWidth: cpuMetrics.width
                    horizontalAlignment: Text.AlignRight
                    text: Strings.percentOne(row.cpu)
                    font: Tokens.font.body.small
                    color: root.byMemory ? Colours.palette.m3onSurfaceVariant : root.accent
                }

                StyledText {
                    Layout.preferredWidth: memMetrics.width
                    horizontalAlignment: Text.AlignRight
                    text: Units.formatBytes(row.mem * 1024)
                    font: Tokens.font.body.small
                    color: root.byMemory ? root.accent : Colours.palette.m3onSurfaceVariant
                }

                IconButton {
                    type: IconButton.Text
                    icon: row.confirming ? "check" : "close"
                    font: Tokens.font.icon.small
                    opacity: row.own ? 1 : 0
                    disabled: !row.own
                    inactiveOnColour: row.confirming ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant

                    onClicked: {
                        if (row.confirming) {
                            ProcessReader.kill(row.pid);
                            root.confirmPid = -1;
                        } else {
                            root.confirmPid = row.pid;
                            confirmTimer.restart();
                        }
                    }
                }
            }
        }
    }
}
