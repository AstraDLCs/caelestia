pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

ColumnLayout {
    id: root

    property real elapsed: Chrono.swElapsed()
    property real fontScale: 1.0
    property real scaleOffset: 1.0
    readonly property string text: Chrono.formatStopwatch(elapsed)
    readonly property int dot: text.lastIndexOf(".")

    readonly property var splits: {
        const out = [];
        let prev = 0;
        for (let i = 0; i < Chrono.laps.length; i++) {
            out.push({
                n: i + 1,
                split: Chrono.laps[i] - prev,
                total: Chrono.laps[i]
            });
            prev = Chrono.laps[i];
        }
        if (out.length >= 3) {
            const vals = out.map(l => l.split);
            const min = Math.min(...vals);
            const max = Math.max(...vals);
            for (const l of out) {
                l.fastest = l.split === min;
                l.slowest = l.split === max;
            }
        }
        return out.reverse();
    }
    readonly property real lapStart: Chrono.laps.length > 0 ? Chrono.laps[Chrono.laps.length - 1] : 0

    // Laps already on screen, so only a new one animates in. The list is rebuilt
    // from scratch on every change, so ListView's add transition can't tell.
    property int seenLaps: -1
    readonly property int lapCount: Chrono.laps.length

    function refresh(): void {
        elapsed = Chrono.swElapsed();
    }

    Component.onCompleted: seenLaps = lapCount
    onLapCountChanged: seenLaps = Math.min(seenLaps, lapCount)

    spacing: Tokens.spacing.large

    FrameAnimation {
        running: Chrono.swRunning && root.visible && Tokens.anim.enabled
        onTriggered: root.refresh()
    }

    Timer {
        running: Chrono.swRunning && root.visible && !Tokens.anim.enabled
        repeat: true
        interval: 50
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Connections {
        function onSwStartChanged(): void {
            root.refresh();
        }

        function onSwAccumChanged(): void {
            root.refresh();
        }

        target: Chrono
    }

    Item {
        id: dial

        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: Tokens.padding.small
        implicitWidth: Math.round(root.width * 0.62)
        implicitHeight: implicitWidth

        CircularProgress {
            anchors.fill: parent
            value: (root.elapsed % 60000) / 60000
            strokeWidth: Tokens.padding.small
            fgColour: Chrono.swRunning ? Colours.palette.m3tertiary : Colours.palette.m3outline
            bgColour: Colours.palette.m3tertiaryContainer
            wavy: Chrono.swRunning
            hasEndIndicator: false
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 0

            Row {
                Layout.alignment: Qt.AlignHCenter

                Digits {
                    anchors.baseline: cs.baseline
                    animate: true
                    text: root.text.slice(0, root.dot)
                    font: Tokens.font.clock.size((root.elapsed >= 3600000 ? 26 : 34) * root.fontScale).weight(Font.Bold).build()
                    colour: Chrono.swStarted && !Chrono.swRunning ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3onSurface
                }

                Digits {
                    id: cs

                    text: root.text.slice(root.dot)
                    font: Tokens.font.clock.size(20 * root.fontScale).weight(Font.Medium).build()
                    colour: Colours.palette.m3tertiary
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Chrono.laps.length > 0 ? qsTr("Lap %1  %2").arg(Chrono.laps.length + 1).arg(Chrono.formatStopwatch(root.elapsed - root.lapStart)) : Chrono.swStarted && !Chrono.swRunning ? qsTr("Paused") : qsTr("Ready")
                color: Colours.palette.m3onSurfaceVariant
                font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
            }
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: Tokens.spacing.medium

        IconButton {
            id: lapButton

            type: IconButton.Tonal
            isRound: true
            icon: Chrono.swRunning ? "flag" : "restart_alt"
            label.animate: true
            disabled: !Chrono.swStarted
            onClicked: Chrono.swRunning ? Chrono.lap() : Chrono.resetStopwatch()
        }

        PlayButton {
            fontScale: root.fontScale
            scaleOffset: root.scaleOffset
            running: Chrono.swRunning
            icon: Chrono.swRunning ? "pause" : "play_arrow"
            onClicked: Chrono.swRunning ? Chrono.pauseStopwatch() : Chrono.startStopwatch()
        }

        Item {
            implicitWidth: lapButton.implicitWidth
        }
    }

    StyledRect {
        id: lapCard

        readonly property real lapRowHeight: lapMetrics.height + Tokens.padding.small * 2

        Layout.fillWidth: true
        Layout.bottomMargin: Tokens.padding.small
        visible: implicitHeight > 0
        implicitHeight: root.splits.length > 0 ? Math.min(root.splits.length, 4) * lapRowHeight + Tokens.padding.small * 2 : 0
        clip: true
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer

        Behavior on implicitHeight {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        TextMetrics {
            id: lapMetrics

            font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
            text: "0"
        }

        ListView {
            anchors.fill: parent
            anchors.margins: Tokens.padding.small
            clip: true
            model: root.splits
            boundsBehavior: Flickable.StopAtBounds

            delegate: Item {
                id: lapRow

                required property var modelData
                required property int index
                readonly property color accent: modelData.fastest ? Colours.palette.m3success : modelData.slowest ? Colours.palette.m3error : Colours.palette.m3onSurface

                width: ListView.view.width
                height: lapCard.lapRowHeight

                Component.onCompleted: {
                    if (index === 0 && root.seenLaps >= 0 && modelData.n > root.seenLaps) {
                        root.seenLaps = modelData.n;
                        enter.start();
                    }
                }

                ParallelAnimation {
                    id: enter

                    Anim {
                        target: rowContent
                        property: "x"
                        from: -Tokens.padding.extraLarge
                        to: 0
                        type: Anim.DefaultSpatial
                    }
                    Anim {
                        target: rowContent
                        property: "opacity"
                        from: 0
                        to: 1
                        type: Anim.DefaultEffects
                    }
                    Anim {
                        target: flash
                        property: "opacity"
                        from: 1
                        to: 0
                        type: Anim.SlowEffects
                    }
                }

                StyledRect {
                    id: flash

                    anchors.fill: parent
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3tertiaryContainer
                    opacity: 0
                }

                RowLayout {
                    id: rowContent

                    width: parent.width
                    height: parent.height
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.leftMargin: Tokens.padding.medium
                        Layout.preferredWidth: lapMetrics.width * 6
                        text: qsTr("Lap %1").arg(lapRow.modelData.n)
                        color: Colours.palette.m3onSurfaceVariant
                        font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
                    }

                    Digits {
                        Layout.fillWidth: true
                        text: Chrono.formatStopwatch(lapRow.modelData.split)
                        font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.DemiBold).build()
                        colour: lapRow.accent
                    }

                    MaterialIcon {
                        text: lapRow.modelData.fastest ? "arrow_upward" : "arrow_downward"
                        color: lapRow.accent
                        fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                        visible: !!(lapRow.modelData.fastest || lapRow.modelData.slowest)
                    }

                    Digits {
                        Layout.rightMargin: Tokens.padding.medium
                        text: Chrono.formatStopwatch(lapRow.modelData.total)
                        font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
                        colour: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }
    }
}
