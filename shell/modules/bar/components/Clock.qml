pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import "../popouts/clock"

StyledRect {
    id: root

    property var bar: null
    readonly property var popouts: bar?.popouts ?? null

    readonly property bool timerMode: Chrono.timerActive || Chrono.timerFinished
    readonly property bool swMode: !timerMode && Chrono.swStarted
    readonly property bool swPaused: swMode && !Chrono.swRunning
    readonly property bool countdown: timerMode || swMode

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property real rawScale: !isNaN(Config.bar.scale) ? Config.bar.scale : 1.0
    readonly property real scaleFactor: rawScale < 1.0 ? Math.sqrt(Math.max(0.1, rawScale)) : rawScale
    readonly property int barThickness: Math.round(Tokens.sizes.bar.innerWidth * scaleFactor)
    readonly property int baseThickness: Tokens.sizes.bar.innerWidth
    readonly property int effectiveThickness: rawScale < 1.0 ? baseThickness : barThickness
    readonly property int iconSize: Math.round(effectiveThickness * 0.42)
    readonly property int textSize: Math.round(effectiveThickness * 0.32)

    readonly property color colour: countdown ? countdownTextColour : Colours.palette.m3tertiary
    readonly property int padding: Config.bar.clock.background ? Tokens.padding.medium : Tokens.padding.extraSmall
    readonly property var font: Tokens.font.body.builders.small.size(root.textSize).scale(1.1)
    readonly property font countdownFont: Tokens.font.body.builders.small.size(root.textSize).scale(1.1).weight(Font.Bold).build()

    // Pomodoro breaks swap primary for tertiary, so the phase reads from the bar alone.
    readonly property color countdownFill: Chrono.timerFinished ? Colours.palette.m3error : Chrono.timerPaused || root.swPaused ? Colours.palette.m3outline : Chrono.pomoBreak ? Colours.palette.m3tertiary : root.swMode ? Colours.palette.m3secondary : Colours.palette.m3primary
    readonly property color countdownFillText: Chrono.timerFinished ? Colours.palette.m3onError : Chrono.timerPaused || root.swPaused ? Colours.palette.m3surface : Chrono.pomoBreak ? Colours.palette.m3onTertiary : root.swMode ? Colours.palette.m3onSecondary : Colours.palette.m3onPrimary
    readonly property color countdownTrack: Chrono.timerFinished ? Colours.palette.m3errorContainer : Chrono.pomoBreak ? Colours.palette.m3tertiaryContainer : Colours.palette.m3secondaryContainer
    readonly property color countdownTextColour: Chrono.timerFinished ? Colours.palette.m3onErrorContainer : Chrono.pomoBreak ? Colours.palette.m3onTertiaryContainer : Colours.palette.m3onSecondaryContainer

    property int swSec: Math.floor(Chrono.swElapsed() / 1000)
    property real frameNow: Date.now()

    // Over an hour shows hours over minutes, otherwise minutes over seconds.
    readonly property list<string> countdownParts: {
        const total = root.swMode ? root.swSec : Chrono.timerFinished ? 0 : Math.ceil(Chrono.timerLeft / 1000);
        const pad = n => n.toString().padStart(2, "0");
        if (total >= 3600)
            return [`${Math.floor(total / 3600)}h`, pad(Math.floor(total / 60) % 60)];
        return [pad(Math.floor(total / 60)), pad(total % 60)];
    }
    readonly property real level: {
        if (root.swMode)
            return (root.swSec % 60) / 60;
        if (!root.countdown || Chrono.timerFinished)
            return 1;
        if (Chrono.timerDuration <= 0)
            return 0;
        const left = Chrono.timerRunning ? Chrono.timerEnd - root.frameNow : Chrono.timerLeft;
        return Math.max(0, Math.min(1, left / Chrono.timerDuration));
    }

    // All three digit pairs share one font: the widest pair sets the scale so the
    // clock does not jitter as the digits change. Seconds are excluded from the
    // width comparison because they change too often to re-measure from.
    function fontFor(text: string, metricWidth: int): font {
        const scale = text === "11" ? 1.15 : Math.min(1.05, Math.max(hourMetrics.width, minMetrics.width) / metricWidth);
        return root.font.width(scale * 100).letterSpacing(scale).build();
    }

    function centerFor(): real {
        return root.isHorizontal ? root.mapToItem(null, root.implicitWidth / 2, 0).x : (root.mapToItem(null, 0, root.implicitHeight / 2).y ?? 0);
    }

    function openPopout(name: string): void {
        const popouts = root.popouts;
        if (!popouts)
            return;

        popouts.currentName = name;
        popouts.currentCenter = root.centerFor();
        popouts.hasCurrent = true;
        if (name === "clock")
            popouts.staysOpen = true;
    }

    function refreshSw(): void {
        swSec = Math.floor(Chrono.swElapsed() / 1000);
    }

    function onActiveScreen(): bool {
        const active = Visibilities.activeBar();
        if (!active || !root.bar)
            return false;
        if (active === root.bar)
            return true;
        return active.screen !== null && root.bar.screen !== null && active.screen.name === root.bar.screen.name;
    }

    implicitWidth: isHorizontal ? (countdown ? (horizontalCountdown.implicitWidth + root.padding * 2) : (horizontalLayout.implicitWidth + root.padding * 2)) : barThickness
    implicitHeight: isHorizontal ? barThickness : (verticalLayout.implicitHeight + root.padding * 2 + (countdown ? countdownCompartment.height + root.padding : 0))

    color: countdown ? Qt.alpha(root.countdownTrack, 0.9) : Qt.alpha(Colours.tPalette.m3surfaceContainer, Config.bar.clock.background ? Config.bar.widgetBackgroundOpacity : 0)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full

    Timer {
        running: root.timerMode && Chrono.timerRunning
        repeat: true
        triggeredOnStart: true
        interval: Math.max(16, Math.min(1000, Chrono.timerDuration / Math.max(1, (root.isHorizontal ? root.width : root.height) * 2)))
        onTriggered: root.frameNow = Date.now()
    }

    Timer {
        running: root.swMode && Chrono.swRunning
        repeat: true
        interval: 250
        triggeredOnStart: true
        onTriggered: root.refreshSw()
    }

    Connections {
        function onSwStartChanged(): void {
            root.refreshSw();
        }

        function onSwAccumChanged(): void {
            root.refreshSw();
        }

        target: Chrono
    }

    Connections {
        function onOpenRequested(page: int): void {
            if (!root.onActiveScreen())
                return;
            root.openPopout("clock");
        }

        function onCloseRequested(): void {
            if (root.popouts && root.popouts.currentName === "clock")
                root.popouts.hasCurrent = false;
        }

        target: Chrono
    }

    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: Chrono.togglePause()
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton

        onClicked: mouse => {
            const popouts = root.popouts;
            if (!popouts)
                return;

            if (mouse.button === Qt.RightButton) {
                if (popouts.hasCurrent && popouts.currentName === "clockcontext") {
                    popouts.hasCurrent = false;
                } else {
                    root.openPopout("clockcontext");
                }
            } else if (mouse.button === Qt.LeftButton) {
                if (popouts.hasCurrent && (popouts.currentName === "clock" || popouts.currentName === "clockcontext")) {
                    popouts.hasCurrent = false;
                } else if (Config.bar.popouts.clock) {
                    root.openPopout("clock");
                }
            }
        }
    }

    RowLayout {
        id: horizontalLayout

        anchors.centerIn: parent
        visible: root.isHorizontal && !root.countdown
        spacing: Tokens.spacing.extraSmall

        Loader {
            asynchronous: true
            active: Config.bar.clock.showIcon
            visible: active

            sourceComponent: MaterialIcon {
                text: "calendar_month"
                color: root.colour
                fontStyle: Tokens.font.icon.builders.medium.size(root.iconSize).build()
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            visible: Config.bar.clock.showDate
            text: Time.format("ddd")
            font: Tokens.font.body.builders.small.size(root.textSize).build()
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            visible: Config.bar.clock.showDate
            text: Time.format("d")
            font: Tokens.font.body.builders.small.size(root.textSize).build()
            color: root.colour
        }

        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: 1
            Layout.preferredHeight: Math.round(root.textSize * 1.3)
            visible: Config.bar.clock.showDate

            color: root.colour
            opacity: 0.2
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: Time.hourShortStr
            font: root.font.build()
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: ":"
            font: root.font.build()
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            text: Time.minuteStr
            font: root.font.build()
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            visible: Config.bar.clock.showSeconds
            text: ":" + Time.format("ss")
            font: root.font.build()
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            visible: Units.twelveHourClock
            text: Time.amPmStr.toLowerCase()
            font: Tokens.font.body.builders.small.size(Math.round(root.textSize * 0.9)).build()
            color: root.colour
        }
    }

    Item {
        id: horizontalCountdown

        anchors.centerIn: parent
        visible: root.isHorizontal && root.countdown
        implicitWidth: horizontalDigits.implicitWidth + Tokens.padding.large * 2
        implicitHeight: horizontalDigits.implicitHeight

        Digits {
            id: horizontalDigits

            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Math.round(root.padding * 0.3)
            text: `${root.countdownParts[0]}:${root.countdownParts[1]}`
            animate: true
            font: root.countdownFont
            colour: root.countdownTextColour
        }
    }

    StyledRect {
        id: horizontalBar

        visible: root.isHorizontal && root.countdown
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Math.round(root.height * 0.3)
        anchors.rightMargin: Math.round(root.height * 0.3)
        anchors.bottomMargin: Math.round(root.height * 0.2)
        implicitHeight: Math.max(3, Math.round(root.textSize * 0.16))
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        color: Qt.alpha(root.countdownTextColour, 0.2)

        StyledRect {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * root.level
            radius: parent.radius
            color: root.countdownFill
        }
    }
    Item {
        id: countdownCompartment

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: root.padding
        height: Math.max(countdownText.implicitHeight, root.textSize) + root.padding * 2
        visible: !root.isHorizontal && root.countdown

        StyledRect {
            anchors.fill: parent
            radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
            color: root.countdownFill
        }

        Column {
            id: countdownText

            anchors.centerIn: parent
            spacing: -Tokens.padding.extraSmall

            Digits {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.countdownParts[0] ?? ""
                animate: true
                font: root.countdownFont
                colour: root.countdownFillText
            }

            Digits {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.countdownParts[1] ?? ""
                animate: true
                font: root.countdownFont
                colour: root.countdownFillText
            }
        }
    }

    ColumnLayout {
        id: verticalLayout

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        visible: !root.isHorizontal
        spacing: Tokens.spacing.extraSmall

        Loader {
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showIcon && !root.countdown
            visible: active

            sourceComponent: MaterialIcon {
                text: "calendar_month"
                color: root.colour
                fontStyle: Tokens.font.icon.builders.medium.size(root.iconSize).build()
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            visible: Config.bar.clock.showDate && !root.countdown

            horizontalAlignment: StyledText.AlignHCenter
            text: Time.format("ddd\nd")
            font: Tokens.font.body.builders.small.size(root.textSize).build()
            color: root.colour
        }

        Rectangle {
            Layout.fillWidth: true
            visible: Config.bar.clock.showDate && !root.countdown
            implicitHeight: 1
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Time.hourStr
            font: root.fontFor(text, hourMetrics.width)
            color: root.colour

            TextMetrics {
                id: hourMetrics

                font: root.font.build()
                text: Time.hourStr
            }
        }

        StyledText {
            Layout.topMargin: -parent.spacing - 4
            Layout.alignment: Qt.AlignHCenter
            text: Time.minuteStr
            font: root.fontFor(text, minMetrics.width)
            color: root.colour

            TextMetrics {
                id: minMetrics

                font: root.font.build()
                text: Time.minuteStr
            }
        }

        StyledText {
            Layout.topMargin: -parent.spacing - 4
            Layout.alignment: Qt.AlignHCenter
            visible: Config.bar.clock.showSeconds
            text: Time.format("ss")
            font: root.fontFor(text, secMetrics.width)
            color: root.colour

            TextMetrics {
                id: secMetrics

                font: root.font.build()
                text: Time.format("ss")
            }
        }

        Loader {
            Layout.topMargin: -parent.spacing - 4
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Units.twelveHourClock
            visible: active

            sourceComponent: StyledText {
                text: Time.amPmStr.toLowerCase()
                font: Tokens.font.body.builders.small.size(Math.round(root.textSize * 0.9)).build()
                color: root.colour
            }
        }
    }
}
