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

    readonly property bool idle: !Chrono.timerActive && !Chrono.timerFinished
    property bool settled: true
    property real fontScale: 1.0
    property real scaleOffset: 1.0
    readonly property list<int> presets: [1, 5, 10, 25, 60]

    property int mode: Chrono.pomoActive ? 1 : 0
    readonly property bool focusMode: mode === 1
    readonly property bool plainBusy: !Chrono.pomoActive && !idle

    // Dial colours: primary normally, tertiary during Pomodoro breaks.
    readonly property color accent: Chrono.pomoBreak ? Colours.palette.m3tertiary : Colours.palette.m3primary
    readonly property color accentContainer: Chrono.pomoBreak ? Colours.palette.m3tertiaryContainer : Colours.palette.m3primaryContainer
    readonly property color textOnAccent: Chrono.pomoBreak ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onPrimaryContainer

    signal statsRequested

    Component.onCompleted: {
        mode = Chrono.requestFocus && !plainBusy ? 1 : mode;
        Chrono.requestFocus = false;
        Chrono.popoutMode = mode;
    }
    Component.onDestruction: Chrono.popoutMode = 0
    onModeChanged: Chrono.popoutMode = mode

    spacing: Tokens.spacing.large

    Connections {
        function onOpenRequested(page: int): void {
            if (page === 1 && !root.plainBusy && !Chrono.pomoActive)
                root.mode = Chrono.requestFocus ? 1 : 0;
            Chrono.requestFocus = false;
        }

        target: Chrono
    }

    // Timer / Focus. Same connected-group style as the presets.
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: Tokens.spacing.extraSmall

        Repeater {
            model: [
                {
                    icon: "hourglass_top",
                    label: qsTr("Timer")
                },
                {
                    icon: "spa",
                    label: qsTr("Focus")
                }
            ]

            IconTextButton {
                required property var modelData
                required property int index
                readonly property bool picked: root.mode === index

                icon: modelData.icon
                text: modelData.label
                font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).build()
                type: IconTextButton.Tonal
                internalChecked: picked
                isRound: true
                activeColour: Colours.palette.m3secondary
                activeOnColour: Colours.palette.m3onSecondary
                disabled: index === 0 ? Chrono.pomoActive : root.plainBusy
                onClicked: root.mode = index
            }
        }

        Item {
            id: statsSlot

            property real reveal: root.focusMode ? 1 : 0

            Layout.leftMargin: -parent.spacing * (1 - Math.min(1, reveal))
            implicitWidth: statsButton.implicitWidth * Math.max(0, reveal)
            implicitHeight: statsButton.implicitHeight
            visible: reveal > 0.001
            z: -1

            Behavior on reveal {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }

            IconButton {
                id: statsButton

                x: -(1 - statsSlot.reveal) * implicitWidth
                anchors.verticalCenter: parent.verticalCenter
                type: IconButton.Tonal
                isRound: true
                icon: "insights"
                padding: Tokens.padding.small
                opacity: Math.max(0, Math.min(1, statsSlot.reveal * 2))
                scale: 0.6 + 0.4 * Math.max(0, Math.min(1.1, statsSlot.reveal))
                rotation: (1 - statsSlot.reveal) * -90
                onClicked: root.statsRequested()
            }
        }
    }

    Item {
        id: dial

        property real frameNow: Date.now()
        // Briefly true after +1 min while running, so that jump still sweeps.
        property bool jumping

        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: Tokens.padding.small
        implicitWidth: Math.round(root.width * 0.62)
        implicitHeight: implicitWidth

        Timer {
            running: Chrono.timerRunning && root.visible
            repeat: true
            triggeredOnStart: true
            interval: Math.max(16, Math.min(1000, Chrono.timerDuration / Math.max(1, Math.PI * dial.width * 2)))
            onTriggered: dial.frameNow = Date.now()
        }

        Connections {
            function onTimerEndChanged(): void {
                dial.frameNow = Date.now();
                if (Chrono.timerRunning) {
                    dial.jumping = true;
                    jumpReset.restart();
                }
            }

            target: Chrono
        }

        Timer {
            id: jumpReset

            interval: 400
            onTriggered: dial.jumping = false
        }

        SequentialAnimation on scale {
            running: Chrono.timerFinished && root.visible && Tokens.anim.enabled
            loops: Animation.Infinite
            alwaysRunToEnd: true

            Anim {
                to: 1.05
                type: Anim.FastSpatial
            }
            Anim {
                to: 1
                type: Anim.SlowSpatial
            }
            PauseAnimation {
                duration: 500
            }
        }

        CircularProgress {
            id: ring

            anchors.fill: parent
            value: {
                if (Chrono.timerFinished)
                    return 1;
                if (Chrono.timerRunning)
                    return Math.max(0, Chrono.timerEnd - dial.frameNow) / Chrono.timerDuration;
                return Chrono.timerActive ? Chrono.timerLeft / Chrono.timerDuration : 1;
            }
            strokeWidth: Tokens.padding.small
            fgColour: Chrono.timerFinished ? Colours.palette.m3error : Chrono.timerPaused ? Colours.palette.m3outline : root.accent
            bgColour: Chrono.timerFinished ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer
            wavy: Chrono.timerRunning
            wavePaused: !root.visible || !root.settled

            Behavior on clampedVal {
                enabled: !Chrono.timerRunning || dial.jumping

                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        Item {
            id: faceSpin

            anchors.centerIn: parent
            width: face.implicitSize
            height: face.implicitSize

            RotationAnimation on rotation {
                from: 0
                to: 360
                duration: 40000
                loops: Animation.Infinite
                running: Chrono.timerRunning && root.visible && Tokens.anim.enabled
                paused: running && !root.settled
            }

            MaterialShape {
                id: face

                anchors.centerIn: parent
                // Fills the ring's inner edge with a small gap, and grows (up to that edge)
                // if the digits would otherwise poke past the shape's scallops.
                implicitSize: Math.min((ring.arcRadius - ring.thickness / 2) * 2, Math.max((ring.arcRadius - ring.thickness / 2 - Tokens.padding.small) * 2, faceText.implicitWidth + Tokens.padding.large * 2))
                shape: Chrono.timerFinished ? MaterialShape.SoftBurst : Chrono.timerRunning ? MaterialShape.Cookie9Sided : Chrono.timerPaused ? MaterialShape.Cookie4Sided : MaterialShape.Circle
                color: Chrono.timerFinished ? Colours.palette.m3errorContainer : Chrono.timerRunning ? root.accentContainer : Colours.tPalette.m3surfaceContainerHigh
                animationEasing: Tokens.anim.expressiveDefaultSpatial
                animationDuration: Tokens.anim.durations.expressiveDefaultSpatial

                Behavior on color {
                    CAnim {}
                }
            }
        }

        ColumnLayout {
            id: faceText

            anchors.centerIn: parent
            spacing: 0

            Digits {
                Layout.alignment: Qt.AlignHCenter
                animate: true
                text: Chrono.formatTimer(Chrono.timerFinished ? 0 : root.focusMode && !Chrono.pomoActive ? Chrono.pomoLength("focus") : Chrono.timerLeft)
                font: Tokens.font.clock.size((Chrono.timerLeft >= 3600000 ? 30 : 38) * root.fontScale).weight(Font.Bold).build()
                colour: Chrono.timerFinished ? Colours.palette.m3onErrorContainer : Chrono.timerRunning ? root.textOnAccent : Colours.palette.m3onSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                animate: true
                text: {
                    if (Chrono.timerFinished)
                        return qsTr("Time's up");
                    if (Chrono.pomoActive) {
                        const phase = Chrono.pomoLabel(Chrono.pomoPhase);
                        if (Chrono.timerRunning)
                            return qsTr("%1 · %2").arg(phase).arg(Time.clockTime(new Date(Chrono.timerEnd)));
                        return Chrono.timerPaused ? qsTr("%1 · paused").arg(phase) : qsTr("Up next: %1").arg(phase);
                    }
                    if (root.focusMode)
                        return qsTr("Focus session");
                    if (Chrono.timerPaused)
                        return qsTr("Paused");
                    if (Chrono.timerRunning)
                        return qsTr("Ends at %1").arg(Time.clockTime(new Date(Chrono.timerEnd)));
                    return Chrono.scrollHintSeen ? qsTr("Ready") : qsTr("Scroll minutes or seconds");
                }
                color: Chrono.timerFinished ? Colours.palette.m3onErrorContainer : Chrono.timerRunning ? root.textOnAccent : Colours.palette.m3onSurfaceVariant
                font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
            }
        }

        WheelHandler {
            property real acc
            property bool lastLeft

            enabled: root.idle && !root.focusMode
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

            onWheel: event => {
                const left = event.x < dial.width / 2;
                if (left !== lastLeft) {
                    acc = 0;
                    lastLeft = left;
                }
                acc += event.angleDelta.y;
                if (Math.abs(acc) >= 120) {
                    const step = left ? 60000 : 5000;
                    Chrono.addTimerTime(acc > 0 ? step : -step);
                    Chrono.markHint("scroll");
                    acc = 0;
                }
            }
        }
    }

    // Presets as a connected group: the picked one squares off and fills.
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: !root.focusMode
        spacing: Tokens.spacing.extraSmall
        opacity: root.idle ? 1 : 0.38
        enabled: root.idle

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Repeater {
            model: root.presets

            TextButton {
                required property int modelData
                readonly property bool picked: Chrono.timerDuration === modelData * 60000

                text: modelData >= 60 ? qsTr("%1h").arg(modelData / 60) : qsTr("%1m").arg(modelData)
                type: TextButton.Tonal
                internalChecked: picked
                isRound: true
                activeColour: Colours.palette.m3primary
                activeOnColour: Colours.palette.m3onPrimary
                font: picked ? Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).weight(Font.Bold).build() : Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).build()
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.small
                onClicked: Chrono.setTimerDuration(modelData * 60000)
            }
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: Tokens.padding.small
        visible: !root.focusMode
        spacing: Tokens.spacing.medium

        IconButton {
            type: IconButton.Tonal
            isRound: true
            icon: root.idle ? "remove" : "restart_alt"
            label.animate: true
            disabled: root.idle && Chrono.timerDuration <= 60000
            onClicked: root.idle ? Chrono.addTimerTime(-60000) : Chrono.resetTimer()
        }

        PlayButton {
            fontScale: root.fontScale
            scaleOffset: root.scaleOffset
            running: Chrono.timerRunning
            icon: Chrono.timerRunning ? "pause" : Chrono.timerFinished ? "replay" : "play_arrow"
            onClicked: Chrono.timerRunning ? Chrono.pauseTimer() : Chrono.startTimer()
        }

        IconButton {
            type: IconButton.Tonal
            isRound: true
            icon: Chrono.timerActive ? "more_time" : "add"
            label.animate: true
            onClicked: Chrono.addTimerTime(60000)
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: root.focusMode && !Chrono.pomoActive
        spacing: Tokens.spacing.extraSmall

        LengthChip {
            phase: "focus"
            minutes: Chrono.pomoFocusMin
            label: qsTr("Focus")
        }

        LengthChip {
            phase: "short"
            minutes: Chrono.pomoShortMin
            label: qsTr("Break")
        }

        LengthChip {
            phase: "long"
            minutes: Chrono.pomoLongMin
            label: qsTr("Long")
        }
    }

    // Rounds in the cycle: done ones fill, the one in progress is tinted.
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: root.focusMode && Chrono.pomoActive
        spacing: Tokens.spacing.extraSmall

        Repeater {
            model: Chrono.pomoRounds

            StyledRect {
                required property int index
                readonly property bool done: index < Chrono.pomoRound
                readonly property bool current: index === Chrono.pomoRound && Chrono.pomoPhase === "focus"

                implicitWidth: current ? Tokens.padding.large * 3 : Tokens.padding.large * 1.5
                implicitHeight: Tokens.padding.small
                radius: Tokens.rounding.full
                color: done ? Colours.palette.m3primary : current ? Colours.palette.m3primaryContainer : Colours.tPalette.m3surfaceContainerHighest

                Behavior on implicitWidth {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.large
        Layout.rightMargin: Tokens.padding.large
        visible: root.focusMode && Chrono.pomoActive && text.length > 0
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        animate: true
        text: Chrono.pomoLine
        color: Chrono.pomoBreak ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
        font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: root.focusMode && !Chrono.pomoActive
        spacing: Tokens.spacing.small

        StyledText {
            text: qsTr("Do Not Disturb while focusing")
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }

        StyledSwitch {
            checked: Chrono.pomoDnd
            onClicked: {
                Chrono.pomoDnd = checked;
                Chrono.save();
            }
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        visible: root.focusMode && !Chrono.pomoActive
        spacing: Tokens.spacing.small

        StyledText {
            text: qsTr("Start the next phase automatically")
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }

        StyledSwitch {
            checked: Chrono.pomoAutoStart
            onClicked: {
                Chrono.pomoAutoStart = checked;
                Chrono.save();
            }
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        Layout.bottomMargin: Tokens.padding.small
        visible: root.focusMode
        spacing: Tokens.spacing.medium

        IconButton {
            type: IconButton.Tonal
            isRound: true
            icon: "stop"
            disabled: !Chrono.pomoActive
            onClicked: Chrono.stopPomodoro()
        }

        PlayButton {
            fontScale: root.fontScale
            scaleOffset: root.scaleOffset
            running: Chrono.timerRunning
            icon: Chrono.timerRunning ? "pause" : "play_arrow"
            onClicked: {
                if (!Chrono.pomoActive)
                    Chrono.startPomodoro();
                else if (Chrono.timerRunning)
                    Chrono.pauseTimer();
                else
                    Chrono.startTimer();
            }
        }

        IconButton {
            type: IconButton.Tonal
            isRound: true
            icon: "skip_next"
            disabled: !Chrono.pomoActive
            onClicked: Chrono.nextPomoPhase(false)
        }
    }

    component LengthChip: StyledRect {
        id: chip

        required property string phase
        required property int minutes
        required property string label

        implicitWidth: Math.max(chipCol.implicitWidth, Tokens.padding.large * 4) + Tokens.padding.medium * 2
        implicitHeight: chipCol.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.large
        color: Colours.palette.m3secondaryContainer

        ColumnLayout {
            id: chipCol

            anchors.centerIn: parent
            spacing: 0

            Digits {
                Layout.alignment: Qt.AlignHCenter
                animate: true
                text: qsTr("%1m").arg(chip.minutes)
                font: Tokens.font.title.builders.small.size(Tokens.font.title.small.pointSize * root.fontScale).weight(Font.Bold).build()
                colour: Colours.palette.m3onSecondaryContainer
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: chip.label
                color: Colours.palette.m3onSecondaryContainer
                font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
            }
        }

        WheelHandler {
            property real acc

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

            onWheel: event => {
                acc += event.angleDelta.y;
                if (Math.abs(acc) >= 120) {
                    Chrono.setPomoLength(chip.phase, chip.minutes + (acc > 0 ? 1 : -1));
                    acc = 0;
                }
            }
        }
    }
}
