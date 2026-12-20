pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

ColumnLayout {
    id: root

    property bool active
    property real reveal: 0
    property real fontScale: 1.0
    property real scaleOffset: 1.0
    readonly property bool empty: FocusStats.totalSessions === 0
    readonly property real weekMax: Math.max(25, ...FocusStats.week.map(d => d.minutes))
    readonly property int weekMinutes: FocusStats.week.reduce((n, d) => n + d.minutes, 0)

    signal back

    // Progress for an element that starts `offset` of the way into the reveal.
    function stage(offset: real): real {
        return Math.max(0, Math.min(1, (reveal - offset) / (1 - offset)));
    }

    function hm(minutes: int): string {
        const h = Math.floor(minutes / 60);
        const m = minutes % 60;
        return h > 0 ? (m > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1h").arg(h)) : qsTr("%1m").arg(m);
    }

    onActiveChanged: {
        if (active) {
            reveal = 0;
            revealAnim.restart();
        }
    }

    Component.onCompleted: {
        if (active)
            revealAnim.restart();
    }

    spacing: Tokens.spacing.medium

    NumberAnimation {
        id: revealAnim

        target: root
        property: "reveal"
        from: 0
        to: 1
        duration: 1100
        easing.type: Easing.OutCubic
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        IconButton {
            type: IconButton.Text
            isRound: true
            icon: "arrow_back"
            padding: Tokens.padding.small
            onClicked: root.back()
        }

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Focus stats")
            color: Colours.palette.m3onSurface
            font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.medium

        Item {
            id: hero

            readonly property real s: root.stage(0)
            readonly property real size: Tokens.padding.large * 9

            implicitWidth: size
            implicitHeight: size

            Item {
                anchors.fill: parent
                rotation: (1 - hero.s) * -140
                scale: 0.5 + 0.5 * hero.s

                MaterialShape {
                    anchors.centerIn: parent
                    implicitSize: hero.size
                    shape: heroHover.hovered ? MaterialShape.SoftBurst : FocusStats.streak > 0 ? MaterialShape.Cookie12Sided : MaterialShape.Circle
                    color: Colours.palette.m3primaryContainer
                    animationEasing: Tokens.anim.expressiveDefaultSpatial
                    animationDuration: Tokens.anim.durations.expressiveDefaultSpatial
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: -Tokens.padding.extraSmall
                opacity: hero.s

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Math.round(FocusStats.streak * hero.s)
                    color: Colours.palette.m3onPrimaryContainer
                    font: Tokens.font.clock.size(40 * root.fontScale).weight(Font.Bold).build()
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: FocusStats.streak === 1 ? qsTr("day streak") : qsTr("days streak")
                    color: Colours.palette.m3onPrimaryContainer
                    font.pointSize: Tokens.font.label.medium.pointSize * root.fontScale
                }
            }

            HoverHandler {
                id: heroHover
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StatTile {
                order: 1
                icon: "today"
                shape: MaterialShape.Cookie6Sided
                fill: Colours.palette.m3secondaryContainer
                ink: Colours.palette.m3onSecondaryContainer
                value: FocusStats.today.sessions
                text: FocusStats.today.sessions === 1 ? qsTr("session today · %1").arg(root.hm(FocusStats.today.minutes)) : qsTr("sessions today · %1").arg(root.hm(FocusStats.today.minutes))
            }

            StatTile {
                order: 2
                icon: "local_fire_department"
                shape: MaterialShape.Clover4Leaf
                fill: Colours.palette.m3tertiaryContainer
                ink: Colours.palette.m3onTertiaryContainer
                value: FocusStats.bestStreak
                text: FocusStats.bestStreak === 1 ? qsTr("day best streak") : qsTr("days best streak")
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        TotalTile {
            order: 3
            label: qsTr("Focused")
            display: root.hm(Math.round(FocusStats.totalMinutes * stage))
        }

        TotalTile {
            order: 4
            label: qsTr("Sessions")
            display: Math.round(FocusStats.totalSessions * stage)
        }

        TotalTile {
            order: 5
            label: qsTr("Cycles")
            display: Math.round(FocusStats.cycles * stage)
        }
    }

    StyledRect {
        id: chart

        readonly property real barArea: Tokens.padding.large * 6

        Layout.fillWidth: true
        Layout.bottomMargin: Tokens.padding.small
        implicitHeight: chartCol.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer
        opacity: root.stage(0.3)

        ColumnLayout {
            id: chartCol

            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Last 7 days")
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Medium).build()
                }

                StyledText {
                    text: root.hm(root.weekMinutes)
                    color: Colours.palette.m3primary
                    font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Repeater {
                    model: FocusStats.week

                    ColumnLayout {
                        id: day

                        required property var modelData
                        required property int index
                        readonly property real grow: root.stage(0.35 + index * 0.06)

                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        spacing: Tokens.spacing.extraSmall

                        Item {
                            Layout.fillWidth: true
                            implicitHeight: chart.barArea

                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: bar.top
                                anchors.bottomMargin: 2
                                visible: dayHover.hovered || (day.modelData.today && day.modelData.minutes > 0)
                                text: root.hm(day.modelData.minutes)
                                color: day.modelData.today ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                            }

                            StyledRect {
                                id: bar

                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: Math.min(parent.width, Tokens.padding.large * 1.6)
                                height: Math.max(width / 2.5, (chart.barArea - Tokens.padding.large) * day.modelData.minutes / root.weekMax * day.grow)
                                radius: Tokens.rounding.full
                                color: day.modelData.today ? Colours.palette.m3primary : day.modelData.minutes > 0 ? Colours.palette.m3secondary : Colours.tPalette.m3surfaceContainerHighest
                                scale: dayHover.hovered ? 1.08 : 1

                                Behavior on scale {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }
                            }

                            HoverHandler {
                                id: dayHover
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: day.modelData.label
                            color: day.modelData.today ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                            font: day.modelData.today ? Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).weight(Font.Bold).build() : Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).build()
                        }
                    }
                }
            }
        }

        StyledText {
            anchors.centerIn: parent
            visible: root.empty
            text: qsTr("Finish a focus session to start your stats")
            color: Colours.palette.m3outline
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }
    }

    component StatTile: StyledRect {
        id: tile

        required property int order
        required property string icon
        required property int shape
        required property color fill
        required property color ink
        required property int value
        required property string text
        readonly property real s: root.stage(order * 0.08)
        readonly property real nudge: Tokens.padding.extraLarge

        Layout.fillWidth: true
        implicitHeight: tileRow.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainerHigh
        opacity: s
        transform: Translate {
            x: (1 - tile.s) * tile.nudge
        }

        RowLayout {
            id: tileRow

            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            spacing: Tokens.spacing.small

            Item {
                implicitWidth: Tokens.padding.large * 2.6
                implicitHeight: implicitWidth

                MaterialShape {
                    anchors.centerIn: parent
                    implicitSize: parent.width
                    shape: tileHover.hovered ? MaterialShape.SoftBurst : tile.shape
                    color: tile.fill
                    animationEasing: Tokens.anim.expressiveFastSpatial
                    animationDuration: Tokens.anim.durations.expressiveFastSpatial
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: tile.icon
                    fill: 1
                    color: tile.ink
                    fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: -2

                StyledText {
                    text: Math.round(tile.value * tile.s)
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: tile.text
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                }
            }
        }

        HoverHandler {
            id: tileHover
        }
    }

    component TotalTile: StyledRect {
        id: total

        required property int order
        required property string label
        property var display
        readonly property real stage: root.stage(order * 0.07)
        readonly property real nudge: Tokens.padding.large

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: totalCol.implicitHeight + Tokens.padding.medium * 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainerHigh
        opacity: stage
        transform: Translate {
            y: (1 - total.stage) * total.nudge
        }

        ColumnLayout {
            id: totalCol

            anchors.centerIn: parent
            spacing: -2

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: total.display
                color: Colours.palette.m3primary
                font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: total.label
                color: Colours.palette.m3onSurfaceVariant
                font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
            }
        }
    }
}
