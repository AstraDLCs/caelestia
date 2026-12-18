pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services

StyledRect {
    id: root

    property real cardWidth: Tokens.sizes.dashboard.perfNetworkCardWidth

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.extraLarge

    implicitWidth: root.cardWidth
    implicitHeight: Tokens.sizes.dashboard.perfNetworkCardHeight

    ServiceRef {
        service: NetworkUsage
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        anchors.bottomMargin: Tokens.padding.medium
        spacing: 0

        RowLayout {
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "swap_vert"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: qsTr("Network")
                font: Tokens.font.title.medium
            }
        }

        Item {
            Layout.topMargin: Tokens.spacing.medium
            Layout.bottomMargin: Tokens.spacing.small
            Layout.fillWidth: true
            Layout.fillHeight: true

            SparklineItem {
                id: sparkline

                property real targetMax: Math.max(NetworkUsage.downloadBuffer.maximum, NetworkUsage.uploadBuffer.maximum, 1024)
                property real smoothMax: targetMax

                function resetScrollState(): void {
                    slideAnim.stop();
                    slideProgress = Tokens.anim.enabled ? (NetworkUsage.downloadBuffer.count >= 4 ? 0.25 : 0.0) : 1.0;
                }

                anchors.fill: parent
                line1: NetworkUsage.uploadBuffer // qmllint disable missing-type
                line1Color: Colours.palette.m3secondary
                line1FillAlpha: 0.15
                line2: NetworkUsage.downloadBuffer // qmllint disable missing-type
                line2Color: Colours.palette.m3tertiary
                line2FillAlpha: 0.2
                maxValue: smoothMax
                historyLength: NetworkUsage.historyLength
                slideProgress: Tokens.anim.enabled ? (NetworkUsage.downloadBuffer.count >= 4 ? 0.25 : 0.0) : 1.0

                onVisibleChanged: {
                    if (visible) {
                        targetMax = Math.max(NetworkUsage.downloadBuffer.maximum, NetworkUsage.uploadBuffer.maximum, 1024);
                        resetScrollState();
                    }
                }

                Connections {
                    function onSamplesUpdated(): void {
                        sparkline.targetMax = Math.max(NetworkUsage.downloadBuffer.maximum, NetworkUsage.uploadBuffer.maximum, 1024);

                        const count = NetworkUsage.downloadBuffer.count;
                        if (!Tokens.anim.enabled || !sparkline.visible || count < 2) {
                            sparkline.resetScrollState();
                            return;
                        }

                        if (count === 2) {
                            slideAnim.stop();
                            sparkline.slideProgress = 0.0;
                            return;
                        }

                        const shifted = sparkline.slideProgress - 1.0;
                        sparkline.slideProgress = shifted;
                        slideAnim.from = shifted;
                        slideAnim.to = shifted + 1.0;
                        slideAnim.restart();
                    }

                    target: NetworkUsage
                }

                // Slide to the new sample over a short window instead of scrolling for the
                // whole interval: a continuously running FrameAnimation repaints the whole
                // dashboard window every frame while the card is open.
                NumberAnimation {
                    id: slideAnim

                    target: sparkline
                    property: "slideProgress"
                    duration: Math.max(120, Math.min(GlobalConfig.dashboard.resourceUpdateInterval, 350))
                    easing.type: Easing.OutCubic
                }

                Behavior on smoothMax {
                    Anim {}
                }
            }

            StyledText {
                anchors.top: parent.top
                anchors.left: parent.left
                text: Units.formatBytes(sparkline.smoothMax, true)
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                visible: NetworkUsage.downloadBuffer.count >= 2
            }

            StyledText {
                anchors.centerIn: parent
                text: qsTr("Collecting data...")
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                visible: NetworkUsage.downloadBuffer.count < 2
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "download"
                color: Colours.palette.m3tertiary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: qsTr("Download")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: Units.formatBytes(NetworkUsage.downloadSpeed ?? 0, true)
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                color: Colours.palette.m3tertiary
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "upload"
                color: Colours.palette.m3secondary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: qsTr("Upload")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: Units.formatBytes(NetworkUsage.uploadSpeed ?? 0, true)
                font: Tokens.font.body.builders.medium.weight(Font.Medium).build()
                color: Colours.palette.m3secondary
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "history"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: qsTr("Total")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                text: `↓${Units.formatBytes(NetworkUsage.downloadTotal ?? 0)} ↑${Units.formatBytes(NetworkUsage.uploadTotal ?? 0)}`
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
