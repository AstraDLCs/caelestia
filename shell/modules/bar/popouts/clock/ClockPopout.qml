pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root


    // Bound by the bar's popout wrapper: the popout scales with the bar preview scale.
    property real scaleOffset: 1.0

    property real fontScale: 1.0

    property bool _isSidebarOpen: false

    property int page: Chrono.timerActive || Chrono.timerFinished || Chrono.pomoActive ? 1 : Chrono.swRunning ? 2 : 0

    property int direction: 1

    // Read here because Tokens needs an Item (for its screen) and Translate isn't one.
    readonly property real slideDistance: Tokens.padding.extraLarge * 2

    readonly property real popoutWidth: 400 * root.scaleOffset

    readonly property real cellSize: Math.ceil(cellMetrics.height) + (Tokens.padding.small * 2 + Tokens.padding.extraSmall) * root.scaleOffset

    readonly property list<var> tabs: [
        {
            icon: "calendar_month",
            label: qsTr("Calendar")
        },
        {
            icon: "hourglass_top",
            label: qsTr("Timer")
        },
        {
            icon: "timer",
            label: qsTr("Stopwatch"),
            fillable: false
        },
        {
            icon: "public",
            label: qsTr("World")
        }
    ]

    property bool statsOpen: false

    property bool settled: false

    property bool warm: false


    // The header time without the suffix the row adds separately. Built rather than
    // formatted because a Qt pattern's `h` follows the locale, not the shell's 12/24-hour
    // switch, and the two would disagree.
    readonly property string clockHead: {
        const h = Units.twelveHourClock ? (Time.hours % 12 === 0 ? 12 : Time.hours % 12) : String(Time.hours).padStart(2, "0");
        return h + ":" + String(Time.minutes).padStart(2, "0");
    }


    function unsettle(): void {
        settled = false;
        settleTimer.restart();
    }


    function select(index: int): void {
        if (index === page)
            return;
        direction = index > page ? 1 : -1;
        page = index;
    }


    onPageChanged: {
        Chrono.popoutPage = page;
        statsOpen = false;
        unsettle();
    }

    onStatsOpenChanged: unsettle()


    // Break the binding so switching tabs sticks while the popout is open. A shortcut
    // can ask for a particular page.
    Component.onCompleted: {
        if (Chrono.requestedPage >= 0) {
            page = Chrono.requestedPage;
            Chrono.requestedPage = -1;
        } else {
            page = page;
        }
        Chrono.popoutPage = page;
    }

    Component.onDestruction: {
        Chrono.popoutPage = -1;
        Chrono.popoutPinned = false;
    }


    implicitWidth: Math.max(popoutWidth, layout.implicitWidth)

    implicitHeight: layout.implicitHeight


    Timer {
        id: settleTimer

        running: true
        interval: 550
        onTriggered: root.settled = true
    }


    Timer {
        running: true
        interval: 400
        onTriggered: root.warm = true
    }


    // A shortcut pressed while the popout is already open just switches page.
    Connections {
        function onOpenRequested(page: int): void {
            if (Chrono.requestedPage < 0)
                return;
            root.select(Chrono.requestedPage);
            Chrono.requestedPage = -1;
        }

        target: Chrono
    }


    TextMetrics {
        id: cellMetrics

        font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Bold).build()
        text: "00"
    }


    ColumnLayout {
        id: layout

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.large * root.scaleOffset

        RowLayout {
            id: headerRow

            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.extraSmall * root.scaleOffset
            Layout.rightMargin: Tokens.padding.small * root.scaleOffset
            Layout.topMargin: Tokens.padding.extraSmall * root.scaleOffset
            spacing: Tokens.spacing.medium * root.scaleOffset

            Item {
                id: badge

                readonly property real size: dayNum.implicitHeight + Tokens.padding.large * 2
                property real spin

                Component.onCompleted: spin = Time.seconds * 6
                implicitWidth: size
                implicitHeight: size

                Connections {
                    function onSecondsChanged(): void {
                        badge.spin += 6;
                    }

                    target: Time
                }

                Item {
                    anchors.fill: parent
                    rotation: badge.spin
                    scale: badgeArea.pressed ? 0.9 : 1

                    Behavior on rotation {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    MaterialShape {
                        anchors.centerIn: parent
                        implicitSize: badge.size
                        shape: badgeArea.pressed ? MaterialShape.Sunny : badgeArea.containsMouse ? MaterialShape.SoftBurst : MaterialShape.Cookie12Sided
                        color: Colours.palette.m3primaryContainer
                        animationEasing: Tokens.anim.expressiveDefaultSpatial
                        animationDuration: Tokens.anim.durations.expressiveDefaultSpatial
                    }
                }

                Row {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: suffix.text ? -1 : 0

                    StyledText {
                        id: dayNum

                        animate: true
                        text: Time.format("d")
                        color: Colours.palette.m3onPrimaryContainer
                        font: Tokens.font.title.builders.large.size(Tokens.font.title.large.pointSize * root.fontScale).weight(Font.Bold).build()
                    }

                    StyledText {
                        id: suffix

                        readonly property int day: Time.date.getDate()

                        anchors.top: dayNum.top
                        anchors.topMargin: Tokens.padding.extraSmall / 2
                        text: {
                            if (!Qt.locale().name.startsWith("en"))
                                return "";
                            if (day % 100 >= 11 && day % 100 <= 13)
                                return "th";
                            return ["th", "st", "nd", "rd"][day % 10] ?? "th";
                        }
                        color: Colours.palette.m3onPrimaryContainer
                        font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                    }
                }

                MouseArea {
                    id: badgeArea

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.select(0);
                        calendar.goToday();
                    }
                }
            }

            ColumnLayout {
                id: dateCol

                Layout.fillWidth: true
                Layout.minimumWidth: implicitWidth
                spacing: 0

                Item {
                    id: headClock

                    property real secs: Chrono.headerSeconds ? 1 : 0
                    readonly property real sf: Math.max(0, Math.min(1, secs))

                    implicitWidth: clockRow.implicitWidth
                    implicitHeight: clockRow.implicitHeight

                    Behavior on secs {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }

                    TapHandler {
                        onDoubleTapped: {
                            Chrono.headerSeconds = !Chrono.headerSeconds;
                            Chrono.save();
                        }
                    }

                    HoverHandler {
                        id: clockHover
                    }

                    StyledRect {
                        anchors.fill: parent
                        anchors.leftMargin: -Tokens.padding.small
                        anchors.rightMargin: -Tokens.padding.small
                        radius: Tokens.rounding.full
                        color: Qt.alpha(Colours.palette.m3tertiary, clockHover.hovered ? 0.08 : 0)
                    }

                    Row {
                        id: clockRow

                        spacing: Tokens.spacing.extraSmall / 2

                        Digits {
                            id: hoursDigits

                            animate: true
                            text: root.clockHead
                            font: Tokens.font.clock.size(34 * root.fontScale).weight(Font.Bold).build()
                            colour: Colours.palette.m3tertiary
                        }

                        Item {
                            anchors.verticalCenter: hoursDigits.verticalCenter
                            implicitWidth: (secChip.implicitWidth + Tokens.spacing.small) * headClock.secs
                            implicitHeight: secChip.implicitHeight
                            visible: headClock.secs > 0.01
                            clip: true

                            StyledRect {
                                id: secChip

                                x: Tokens.spacing.small
                                implicitWidth: secDigits.implicitWidth + Tokens.padding.small * 2
                                implicitHeight: secDigits.implicitHeight + Tokens.padding.extraSmall
                                radius: Tokens.rounding.full
                                color: Colours.palette.m3tertiaryContainer
                                opacity: headClock.sf
                                scale: 0.6 + 0.4 * headClock.sf

                                Digits {
                                    id: secDigits

                                    anchors.centerIn: parent
                                    animate: Chrono.headerSeconds
                                    text: Time.format("ss")
                                    font: Tokens.font.clock.size(16 * root.fontScale).weight(Font.Bold).build()
                                    colour: Colours.palette.m3onTertiaryContainer
                                }
                            }
                        }

                        StyledText {
                            anchors.baseline: hoursDigits.baseline
                            leftPadding: Tokens.spacing.extraSmall
                            visible: Units.twelveHourClock
                            text: Time.amPmStr.toLowerCase()
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).weight(Font.Bold).build()
                        }
                    }
                }

                StyledText {
                    text: Time.format("dddd")
                    color: Colours.palette.m3primary
                    font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                }

                StyledText {
                    text: Time.format("MMMM yyyy")
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
                }
            }

            // It's a toggle, so it changes shape with its state: fully round on the week,
            // squarer on the countdown, squarer still while pressed. The days left sit in
            // a nested badge whose corners follow the chip's (inner = outer - inset).
            StyledRect {
                id: chip

                readonly property var next: Countdowns.upcoming[0] ?? null
                readonly property bool showCountdown: Chrono.chipCountdown && next !== null
                readonly property int daysLeft: next ? Countdowns.daysUntil(next.date) : 0
                readonly property bool today: showCountdown && daysLeft === 0
                readonly property real inset: Tokens.padding.extraSmall
                readonly property real weekWidth: weekLabel.implicitWidth + Tokens.padding.medium * 2
                readonly property real cdFixed: Tokens.padding.small + cdIcon.implicitWidth + Tokens.spacing.small * 2 + cdBadge.implicitWidth + inset
                // The chip asks for its natural width but may shrink (the date column
                // can't), so a long countdown name is cut to whatever width it gets
                // instead of pushing the popout wider.
                readonly property real naturalWidth: weekWidth + (cdFixed + nameMetrics.advanceWidth - weekWidth) * f
                readonly property real maxText: Math.max(0, width - cdFixed)
                property real face: showCountdown ? 1 : 0
                readonly property real f: Math.max(0, Math.min(1, face))

                Layout.fillWidth: true
                Layout.preferredWidth: naturalWidth
                Layout.maximumWidth: naturalWidth
                Layout.minimumWidth: weekWidth
                implicitWidth: naturalWidth
                implicitHeight: weekLabel.implicitHeight + Tokens.padding.small * 2
                radius: chipArea.pressed ? Tokens.rounding.small : showCountdown ? Tokens.rounding.medium : height / 2
                color: showCountdown ? Colours.palette.m3primaryContainer : Colours.palette.m3tertiaryContainer
                clip: true

                Behavior on face {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                Behavior on radius {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                SequentialAnimation {
                    id: shrug

                    Anim {
                        target: chip
                        property: "scale"
                        to: 0.9
                        type: Anim.FastSpatial
                    }
                    Anim {
                        target: chip
                        property: "scale"
                        to: 1
                        type: Anim.DefaultSpatial
                    }
                }

                StateLayer {
                    id: chipArea

                    radius: chip.radius
                    color: chip.showCountdown ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onTertiaryContainer
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!chip.next) {
                            shrug.restart();
                            return;
                        }
                        Chrono.chipCountdown = !Chrono.chipCountdown;
                        Chrono.save();
                    }
                }

                StyledText {
                    id: weekLabel

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: (parent.height - height) / 2 - chip.face * parent.height
                    opacity: 1 - chip.f
                    text: qsTr("Week %1").arg(calendar.isoWeek(Time.date))
                    color: Colours.palette.m3onTertiaryContainer
                    font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).weight(Font.Bold).build()
                }

                Item {
                    id: countdownFace

                    width: parent.width
                    height: parent.height
                    y: (1 - chip.face) * parent.height
                    opacity: chip.f

                    MaterialIcon {
                        id: cdIcon

                        x: Tokens.padding.small
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.today ? "celebration" : "event"
                        fill: 1
                        color: Colours.palette.m3onPrimaryContainer
                        fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                    }

                    StyledText {
                        x: cdIcon.x + cdIcon.implicitWidth + Tokens.spacing.small
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(nameMetrics.advanceWidth + 1, chip.maxText)
                        elide: Text.ElideRight
                        text: chip.next?.name ?? ""
                        color: Colours.palette.m3onPrimaryContainer
                        font.pointSize: Tokens.font.label.large.pointSize * root.fontScale

                        TextMetrics {
                            id: nameMetrics

                            font.pointSize: Tokens.font.label.large.pointSize * root.fontScale
                            text: chip.next?.name ?? ""
                        }
                    }

                    StyledRect {
                        id: cdBadge

                        anchors.right: parent.right
                        anchors.rightMargin: chip.inset
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: Math.max(implicitHeight, cdDays.implicitWidth + Tokens.padding.small * 2)
                        implicitHeight: chip.height - chip.inset * 2
                        radius: Math.max(0, chip.radius - chip.inset)
                        color: chip.today ? Colours.palette.m3tertiary : Colours.palette.m3primary

                        StyledText {
                            id: cdDays

                            anchors.centerIn: parent
                            text: !chip.next ? "" : chip.daysLeft === 0 ? qsTr("Today") : chip.daysLeft === 1 ? qsTr("1 day") : qsTr("%1d").arg(chip.daysLeft)
                            color: chip.today ? Colours.palette.m3onTertiary : Colours.palette.m3onPrimary
                            font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).weight(Font.Bold).build()
                        }
                    }
                }
            }
        }

        StyledRect {
            id: tabBar

            readonly property real pad: Tokens.padding.extraSmall
            readonly property real gap: Tokens.spacing.extraSmall

            function edge(trailing: bool): real {
                void tabRepeater.count;
                let x = pad;
                for (let i = 0; i < root.page; i++)
                    x += (tabRepeater.itemAt(i)?.compactWidth ?? 0) + gap;
                return trailing ? x + (tabRepeater.itemAt(root.page)?.expandedWidth ?? 0) : x;
            }

            Layout.alignment: Qt.AlignHCenter
            implicitWidth: tabRow.implicitWidth + pad * 2
            implicitHeight: tabRow.implicitHeight + pad * 2
            radius: Tokens.rounding.full
            color: Colours.tPalette.m3surfaceContainerHigh

            StyledRect {
                id: indicator

                property real leadingEdge: tabBar.edge(false)
                property real trailingEdge: tabBar.edge(true)

                x: leadingEdge
                y: tabBar.pad
                width: trailingEdge - leadingEdge
                height: tabRow.height
                radius: Tokens.rounding.full
                color: Colours.palette.m3secondaryContainer

                Behavior on leadingEdge {
                    Anim {
                        type: root.direction > 0 ? Anim.DefaultSpatial : Anim.FastSpatial
                    }
                }

                Behavior on trailingEdge {
                    Anim {
                        type: root.direction > 0 ? Anim.FastSpatial : Anim.DefaultSpatial
                    }
                }
            }

            RowLayout {
                id: tabRow

                anchors.fill: parent
                anchors.margins: tabBar.pad
                spacing: tabBar.gap

                Repeater {
                    id: tabRepeater

                    model: root.tabs

                    Item {
                        id: tab

                        required property var modelData
                        required property int index
                        readonly property bool selected: root.page === index
                        readonly property bool busy: (index === 1 && (Chrono.timerRunning || Chrono.timerFinished || Chrono.pomoActive)) || (index === 2 && Chrono.swRunning)

                        readonly property real hPad: Tokens.padding.large
                        readonly property real nudge: Tokens.padding.medium
                        readonly property real compactWidth: tabIcon.implicitWidth + hPad * 2
                        readonly property real expandedWidth: compactWidth + Tokens.spacing.small + labelMetrics.advanceWidth
                        property real reveal: selected ? 1 : 0

                        implicitWidth: compactWidth + (expandedWidth - compactWidth) * Math.max(0, reveal)
                        implicitHeight: tabIcon.implicitHeight + Tokens.padding.medium * 2
                        clip: true

                        onSelectedChanged: {
                            if (selected)
                                iconPop.restart();
                        }

                        Behavior on reveal {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }

                        TextMetrics {
                            id: labelMetrics

                            font: label.font
                            text: tab.modelData.label
                        }

                        StateLayer {
                            radius: Tokens.rounding.full
                            color: tab.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                            onClicked: root.select(tab.index)
                        }

                        MaterialIcon {
                            id: tabIcon

                            x: tab.hPad
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.icon
                            fill: tab.selected && tab.modelData.fillable !== false ? 1 : 0
                            color: tab.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale

                            Behavior on fill {
                                Anim {
                                    type: Anim.DefaultEffects
                                }
                            }

                            Anim {
                                id: iconPop

                                target: tabIcon
                                property: "scale"
                                from: 0.6
                                to: 1
                                type: Anim.FastSpatial
                            }

                            StyledRect {
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.rightMargin: -2
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: Tokens.rounding.full
                                color: Chrono.timerFinished && tab.index === 1 ? Colours.palette.m3error : Colours.palette.m3primary
                                scale: tab.busy && !tab.selected ? 1 : 0
                                opacity: scale > 0 ? 1 : 0

                                Behavior on scale {
                                    Anim {
                                        type: Anim.FastSpatial
                                    }
                                }
                            }
                        }

                        StyledText {
                            id: label

                            x: tabIcon.x + tabIcon.implicitWidth + Tokens.spacing.small
                            anchors.verticalCenter: parent.verticalCenter
                            text: tab.modelData.label
                            color: Colours.palette.m3onSecondaryContainer
                            font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).weight(Font.Bold).build()
                            opacity: Math.max(0, Math.min(1, tab.reveal * 1.5 - 0.5))
                            transform: Translate {
                                x: -tab.nudge * (1 - Math.max(0, Math.min(1, tab.reveal)))
                            }
                        }
                    }
                }
            }
        }

        Item {
            id: pages

            readonly property list<Item> items: [calendar, timer, stopwatch, world]

            Layout.fillWidth: true
            implicitHeight: root.statsOpen ? stats.implicitHeight : items[root.page].implicitHeight

            CalendarPage {
                id: calendar

                anchors.left: parent.left
                anchors.right: parent.right
                cellSize: root.cellSize
                fontScale: root.fontScale
                scaleOffset: root.scaleOffset
                settled: root.settled
                opacity: root.page === 0 ? 1 : 0
                visible: opacity > 0
                transform: PageSlide {
                    index: 0
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            Loader {
                id: timer

                anchors.left: parent.left
                anchors.right: parent.right
                active: root.page === 1 || root.warm
                asynchronous: root.page !== 1
                opacity: root.page === 1 && !root.statsOpen ? 1 : 0
                visible: opacity > 0

                sourceComponent: TimerPage {
                    settled: root.settled
                    fontScale: root.fontScale
                    scaleOffset: root.scaleOffset
                    onStatsRequested: root.statsOpen = true
                }

                transform: [
                    PageSlide {
                        index: 1
                    },
                    Translate {
                        x: root.statsOpen ? -root.slideDistance : 0

                        Behavior on x {
                            Anim {
                                type: Anim.DefaultSpatial
                            }
                        }
                    }
                ]

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            Loader {
                id: stats

                anchors.left: parent.left
                anchors.right: parent.right
                active: root.statsOpen || root.warm
                asynchronous: !root.statsOpen
                opacity: root.statsOpen ? 1 : 0
                visible: opacity > 0
                transform: Translate {
                    x: root.statsOpen ? 0 : root.slideDistance

                    Behavior on x {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }
                }

                sourceComponent: StatsPage {
                    active: root.statsOpen
                    fontScale: root.fontScale
                    scaleOffset: root.scaleOffset
                    onBack: root.statsOpen = false
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            Loader {
                id: stopwatch

                anchors.left: parent.left
                anchors.right: parent.right
                active: root.page === 2 || root.warm
                asynchronous: root.page !== 2
                opacity: root.page === 2 ? 1 : 0
                visible: opacity > 0
                transform: PageSlide {
                    index: 2
                }

                sourceComponent: StopwatchPage {
                    fontScale: root.fontScale
                    scaleOffset: root.scaleOffset
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            Loader {
                id: world

                anchors.left: parent.left
                anchors.right: parent.right
                active: root.page === 3 || root.warm
                asynchronous: root.page !== 3
                opacity: root.page === 3 ? 1 : 0
                visible: opacity > 0
                transform: PageSlide {
                    index: 3
                }

                sourceComponent: WorldPage {
                    fontScale: root.fontScale
                    scaleOffset: root.scaleOffset
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }


    component PageSlide: Translate {
        required property int index

        x: Math.sign(index - root.page) * root.slideDistance

        Behavior on x {
            Anim {
                type: Anim.DefaultSpatial
            }
        }
    }
}
