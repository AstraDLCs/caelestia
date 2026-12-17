pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus

ColumnLayout {
    id: root

    required property real cellSize
    property real fontScale: 1.0
    property real scaleOffset: 1.0

    property bool settled: true

    readonly property real gap: 2

    readonly property real cellWidth: Math.floor((card.width - card.pad * 2 - gap * 6) / 7)

    readonly property real stepX: cellWidth + gap

    readonly property real stepY: cellSize + gap


    property date shown: {
        const now = new Date();
        return new Date(now.getFullYear(), now.getMonth(), 1);
    }

    readonly property int month: shown.getMonth()

    readonly property int year: shown.getFullYear()

    readonly property string todayKey: Time.format("yyyy-MM-dd")

    readonly property bool onCurrentMonth: todayKey.startsWith(Qt.formatDate(shown, "yyyy-MM"))


    readonly property int firstDay: Time.locale.firstDayOfWeek

    readonly property int offset: (new Date(year, month, 1).getDay() - firstDay + 7) % 7

    readonly property int rows: Math.ceil((offset + new Date(year, month + 1, 0).getDate()) / 7)

    readonly property var days: {
        const out = [];
        for (let i = 0; i < 42; i++)
            out.push(new Date(year, month, 1 - root.offset + i));
        return out;
    }


    property real slide

    property date selectedDate: new Date()

    property date previousToday

    readonly property var selectedEvents: CalendarEvents.eventsOn(root.selectedDate)

    readonly property string selectedLabel: root.isToday(root.selectedDate) ? qsTr("Today") : Time.locale.toString(root.selectedDate, "ddd d MMM")

    property date composeDate: new Date()

    readonly property var upcomingRows: {
        const rows = Countdowns.upcoming.slice(0, 3).map(c => ({
                    kind: "countdown",
                    id: c.id,
                    name: c.name,
                    key: c.date,
                    created: c.created
                }));
        const h = footerHoliday;
        if (h) {
            const key = Qt.formatDate(h.date, "yyyy-MM-dd");
            if (!rows.some(x => x.key === key))
                rows.push({
                    kind: "holiday",
                    name: h.name,
                    key: key,
                    hovered: h.hovered
                });
        }
        return rows.sort((a, b) => a.key.localeCompare(b.key));
    }


    // The holiday under the pointer if there is one, otherwise the next one coming up.
    readonly property var footerHoliday: {
        const hov = hovered >= 0 ? Holidays.nameFor(days[hovered]) : "";
        if (hov)
            return {
                date: days[hovered],
                name: hov,
                hovered: true
            };
        void Holidays.byDate;
        void todayKey;
        return Holidays.next();
    }

    readonly property var cells: {
        const out = [];
        const hol = Holidays.byDate;
        const cd = Countdowns.byDate;
        for (let i = 0; i < rows * 7; i++) {
            const d = days[i];
            const key = Qt.formatDate(d, "yyyy-MM-dd");
            const dow = d.getDay();
            out.push({
                day: d,
                num: d.getDate(),
                key: key,
                inMonth: d.getMonth() === month,
                today: key === todayKey,
                weekend: dow === 0 || dow === 6,
                holiday: hol[key] !== undefined,
                counted: cd[key] !== undefined,
                addable: key >= todayKey
            });
        }
        return out;
    }


    readonly property int todayIndex: cells.findIndex(c => c.today)

    property int hovered: -1


    function sameDay(a: date, b: date): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }


    function isToday(d: date): bool {
        return root.sameDay(d, Time.date);
    }


    function select(d: date): void {
        root.selectedDate = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        if (d.getMonth() !== root.month || d.getFullYear() !== root.year)
            shown = new Date(d.getFullYear(), d.getMonth(), 1);
    }


    function eventTime(event: var): string {
        if (event.allDay)
            return qsTr("All day");
        return Time.clockTime(event.start);
    }


    function agendaHint(): string {
        if (!CalendarEvents.configured)
            return qsTr("No calendars yet - click to add one");
        if (CalendarEvents.errors.length > 0)
            return qsTr("Could not read %1 - click to check the address").arg(CalendarEvents.errors[0].source);

        return qsTr("No events");
    }

    function openCalendarSettings(): void {
        const pageIdx = PageCompRegistry.categoryIdxForKey("services");
        if (pageIdx < 0)
            return;

        Countdowns.adding = false;
        WindowFactory.create(null, {
            initialPageIdx: pageIdx,
            initialSubPage: "calendar"
        });
    }


    function beginAdd(d: date): void {
        composeDate = d;
        nameInput.text = "";
        Countdowns.adding = true;
        focusDelay.restart();
    }


    function commitAdd(): void {
        Countdowns.add(nameInput.text, Qt.formatDate(composeDate, "yyyy-MM-dd"));
        cancelAdd();
    }


    function cancelAdd(): void {
        Countdowns.adding = false;
        nameInput.text = "";
    }


    function gridIndexOf(key: string): int {
        return cells.findIndex(c => c.key === key);
    }

    function cellAt(p: point): int {
        const col = Math.floor(p.x / stepX);
        const row = Math.floor(p.y / stepY);
        if (col < 0 || col > 6 || row < 0 || row >= rows)
            return -1;
        return row * 7 + col;
    }

    function isoWeek(d: date): int {
        const t = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        t.setDate(t.getDate() + 3 - (t.getDay() + 6) % 7);
        const jan4 = new Date(t.getFullYear(), 0, 4);
        return 1 + Math.round(((t - jan4) / 86400000 - 3 + (jan4.getDay() + 6) % 7) / 7);
    }


    function go(delta: int): void {
        shown = new Date(year, month + delta, 1);
        slideIn.from = Tokens.padding.extraLarge * 1.5 * Math.sign(delta);
        slideIn.restart();
    }


    function goToday(): void {
        const now = new Date();
        const delta = (now.getFullYear() - year) * 12 + now.getMonth() - month;
        if (delta !== 0)
            go(delta);
    }


    onYearChanged: Holidays.ensureYear(year)

    Component.onCompleted: {
        Holidays.ensureYear(year);
        // Opening the calendar is the moment its contents matter, so that is when a
        // stale event list is re-read rather than only on the service's own timer.
        CalendarEvents.refresh();
        root.previousToday = Time.date;
    }


    Component.onDestruction: Countdowns.adding = false


    spacing: Tokens.spacing.small

    Connections {
        function onDateChanged(): void {
            const now = Time.date;
            const previous = root.previousToday;
            if (root.sameDay(now, previous))
                return;
            if (root.sameDay(root.selectedDate, previous))
                root.selectedDate = now;
            if (root.sameDay(root.composeDate, previous))
                root.composeDate = now;
            if (root.shown.getFullYear() === previous.getFullYear() && root.shown.getMonth() === previous.getMonth())
                root.shown = new Date(now.getFullYear(), now.getMonth(), 1);
            root.previousToday = now;
        }

        target: Time
    }


    Timer {
        id: focusDelay

        interval: 60
        onTriggered: nameInput.forceActiveFocus()
    }


    ParallelAnimation {
        id: slideIn

        property alias from: slideAnim.from

        Anim {
            id: slideAnim

            target: root
            property: "slide"
            to: 0
            type: Anim.DefaultSpatial
        }
        Anim {
            target: grid
            property: "opacity"
            from: 0
            to: 1
            type: Anim.DefaultEffects
        }
    }


    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        IconButton {
            isRound: true
            icon: "chevron_left"
            type: IconButton.Text
            font: Tokens.font.icon.builders.small.size(Tokens.font.icon.small.pointSize * root.fontScale).weight(Font.Bold).build()
            padding: Tokens.padding.small
            onClicked: root.go(-1)
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: title.implicitHeight + Tokens.padding.extraSmall * 2

            StateLayer {
                color: Colours.palette.m3primary
                radius: pressed ? Tokens.rounding.small : height / 2
                disabled: root.onCurrentMonth
                onClicked: root.goToday()

                Behavior on radius {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            StyledText {
                id: title

                anchors.centerIn: parent
                anchors.horizontalCenterOffset: root.slide * 0.5
                animate: true
                text: `${Time.locale.standaloneMonthName(root.month)} ${root.year}`
                color: Colours.palette.m3primary
                font: Tokens.font.title.builders.small.size(Tokens.font.title.small.pointSize * root.fontScale).capitalisation(Font.Capitalize).weight(Font.DemiBold).build()
            }
        }

        Item {
            Layout.fillHeight: true
            implicitWidth: root.onCurrentMonth ? 0 : todayButton.implicitWidth
            clip: implicitWidth < todayButton.implicitWidth

            Behavior on implicitWidth {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            IconButton {
                id: todayButton

                anchors.verticalCenter: parent.verticalCenter
                isRound: true
                icon: "today"
                type: IconButton.Tonal
                font: Tokens.font.icon.builders.small.size(Tokens.font.icon.small.pointSize * root.fontScale).build()
                padding: Tokens.padding.small
                scale: root.onCurrentMonth ? 0.4 : 1
                opacity: root.onCurrentMonth ? 0 : 1
                onClicked: root.goToday()

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }

        IconButton {
            isRound: true
            icon: "chevron_right"
            type: IconButton.Text
            font: Tokens.font.icon.builders.small.size(Tokens.font.icon.small.pointSize * root.fontScale).weight(Font.Bold).build()
            padding: Tokens.padding.small
            onClicked: root.go(1)
        }
    }


    StyledRect {
        id: card

        readonly property real pad: Tokens.padding.small

        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + pad * 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer

        Column {
            id: body

            anchors.centerIn: parent
            spacing: root.gap

            Row {
                spacing: root.gap

                Repeater {
                    model: 7

                    StyledText {
                        required property int index
                        readonly property int day: ((root.firstDay + index - 1) % 7) + 1

                        width: root.cellWidth
                        height: root.cellSize * 0.7
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: Time.locale.dayName(day, Locale.NarrowFormat)
                        color: day === 6 || day === 7 ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
                        font: Tokens.font.body.builders.small.size(Tokens.font.body.small.pointSize * root.fontScale).weight(Font.Bold).build()
                    }
                }
            }

            Item {
                id: grid

                implicitWidth: root.stepX * 7 - root.gap
                implicitHeight: root.stepY * root.rows - root.gap

                HoverHandler {
                    id: gridHover

                    cursorShape: root.hovered >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPointChanged: {
                        if (hovered)
                            root.hovered = root.cellAt(point.position);
                    }
                    onHoveredChanged: {
                        if (!hovered)
                            root.hovered = -1;
                    }
                }

                TapHandler {
                    onTapped: eventPoint => {
                        const i = root.cellAt(eventPoint.position);
                        if (i >= 0)
                            root.select(root.cells[i].day);
                    }
                }

                StyledRect {
                    id: hoverBlob

                    readonly property int target: Math.max(0, root.hovered)

                    x: root.stepX * (target % 7) + root.slide
                    y: root.stepY * Math.floor(target / 7)
                    width: root.cellWidth
                    height: root.cellSize
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3secondaryContainer
                    opacity: root.hovered >= 0 ? 1 : 0
                    scale: root.hovered >= 0 ? 1 : 0.5

                    Behavior on x {
                        enabled: hoverBlob.opacity > 0

                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Behavior on y {
                        enabled: hoverBlob.opacity > 0

                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Behavior on opacity {
                        Anim {
                            type: Anim.FastEffects
                        }
                    }

                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }
                }

                // The rotation goes on a plain wrapper Item rather than the MaterialShape
                // itself: spinning the shape directly made the GUI thread rebuild it every
                // frame. Turning a parent is just a transform, so no layer is needed.
                Item {
                    id: todayShape

                    readonly property int index: Math.max(0, root.todayIndex)
                    readonly property int row: Math.floor(index / 7)

                    x: root.stepX * (index % 7) + (root.cellWidth - root.cellSize) / 2 + root.slide * (1 + row * 0.18)
                    y: root.stepY * row
                    width: root.cellSize
                    height: root.cellSize
                    scale: root.todayIndex >= 0 ? 1 : 0
                    visible: scale > 0

                    Behavior on scale {
                        Anim {
                            type: Anim.DefaultSpatial
                        }
                    }

                    RotationAnimation on rotation {
                        from: 0
                        to: 360
                        duration: 24000
                        loops: Animation.Infinite
                        running: todayShape.visible && root.visible && Tokens.anim.enabled
                        paused: running && !root.settled
                    }

                    MaterialShape {
                        anchors.centerIn: parent
                        implicitSize: root.cellSize
                        shape: root.hovered === root.todayIndex ? MaterialShape.SoftBurst : MaterialShape.Sunny
                        color: Colours.palette.m3primary
                        animationEasing: Tokens.anim.expressiveFastSpatial
                        animationDuration: Tokens.anim.durations.expressiveFastSpatial
                    }
                }

                Column {
                    spacing: root.gap

                    Repeater {
                        model: root.rows

                        Row {
                            id: week

                            required property int index

                            spacing: root.gap
                            transform: Translate {
                                x: root.slide * (1 + week.index * 0.18)
                            }

                            Repeater {
                                model: 7

                                Item {
                                    id: cell

                                    required property int index
                                    readonly property int gridIndex: week.index * 7 + index
                                    readonly property var c: root.cells[gridIndex] ?? ({})
                                    readonly property bool inMonth: c.inMonth ?? false
                                    readonly property bool today: c.today ?? false
                                    readonly property bool weekend: c.weekend ?? false
                                    readonly property bool holiday: c.holiday ?? false
                                    readonly property bool counted: c.counted ?? false

                                    width: root.cellWidth
                                    height: root.cellSize

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: cell.c.num ?? ""
                                        color: cell.today ? Colours.palette.m3onPrimary : root.hovered === cell.gridIndex ? Colours.palette.m3onSecondaryContainer : cell.weekend || cell.holiday ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                                        opacity: cell.inMonth || cell.today ? 1 : 0.38
                                        font: cell.today || cell.holiday ? Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Bold).build() : Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).build()
                                    }

                                    // Markers under the number: primary for your countdowns,
                                    // tertiary for holidays.
                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: Tokens.padding.extraSmall
                                        spacing: 2
                                        opacity: cell.inMonth || cell.today ? 1 : 0.38

                                        StyledRect {
                                            implicitWidth: 4
                                            implicitHeight: 4
                                            radius: Tokens.rounding.full
                                            visible: cell.counted
                                            color: cell.today ? Colours.palette.m3onPrimary : Colours.palette.m3primary
                                        }

                                        StyledRect {
                                            implicitWidth: 4
                                            implicitHeight: 4
                                            radius: Tokens.rounding.full
                                            visible: cell.holiday
                                            color: cell.today ? Colours.palette.m3onPrimary : Colours.palette.m3tertiary
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.extraSmall
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: root.selectedLabel
                color: Colours.palette.m3primary
                font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                elide: Text.ElideRight
            }

            IconButton {
                isRound: true
                icon: "event"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.size(Tokens.font.icon.small.pointSize * root.fontScale).build()
                padding: Tokens.padding.extraSmall
                disabled: Qt.formatDate(root.selectedDate, "yyyy-MM-dd") < root.todayKey
                onClicked: root.beginAdd(root.selectedDate)
            }
        }

        Repeater {
            model: root.selectedEvents.length > 0 ? root.selectedEvents : [null]

            delegate: Item {
                id: eventRow

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: eventRow.modelData ? eventText.implicitHeight : hint.implicitHeight

                Column {
                    id: eventText

                    width: parent.width
                    spacing: 0
                    visible: eventRow.modelData !== null

                    Row {
                        width: parent.width
                        spacing: Tokens.spacing.small

                        StyledText {
                            width: 74
                            text: eventRow.modelData ? root.eventTime(eventRow.modelData) : ""
                            color: Colours.palette.m3primary
                            font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                            elide: Text.ElideRight
                        }

                        StyledText {
                            width: parent.width - 74 - parent.spacing
                            text: eventRow.modelData?.summary ?? ""
                            color: Colours.palette.m3onSurface
                            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        width: parent.width - 74 - Tokens.spacing.small
                        x: 74 + Tokens.spacing.small
                        text: eventRow.modelData?.location ?? ""
                        color: Colours.palette.m3onSurfaceVariant
                        font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                        elide: Text.ElideRight
                        visible: text.length > 0
                    }
                }

                StyledText {
                    id: hint

                    width: parent.width
                    visible: eventRow.modelData === null
                    text: root.agendaHint()
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                    wrapMode: Text.Wrap
                }

                StateLayer {
                    anchors.fill: parent
                    radius: Tokens.rounding.medium
                    disabled: eventRow.modelData !== null || CalendarEvents.configured
                    onClicked: root.openCalendarSettings()
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        Item {
            id: composer

            property real reveal: Countdowns.adding ? 1 : 0

            Layout.fillWidth: true
            implicitHeight: composerCard.implicitHeight * Math.max(0, reveal)
            visible: reveal > 0
            clip: true

            Behavior on reveal {
                Anim {
                    type: Anim.DefaultSpatial
                }
            }

            StyledRect {
                id: composerCard

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                implicitHeight: composerRow.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.large
                color: Colours.palette.m3primaryContainer
                scale: 0.94 + 0.06 * Math.min(1, composer.reveal)

                RowLayout {
                    id: composerRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.small
                    spacing: Tokens.spacing.small

                    DateBadge {
                        dateKey: Qt.formatDate(root.composeDate, "yyyy-MM-dd")
                        fill: Colours.palette.m3primary
                        ink: Colours.palette.m3onPrimary
                        showDays: false
                    }

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: nameInput.implicitHeight

                        TextInput {
                            id: nameInput

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            color: Colours.palette.m3onPrimaryContainer
                            selectionColor: Colours.palette.m3primary
                            selectedTextColor: Colours.palette.m3onPrimary
                            font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Medium).build()
                            maximumLength: 40
                            clip: true
                            onAccepted: {
                                if (nameInput.text.trim())
                                    root.commitAdd();
                            }
                            Keys.onEscapePressed: event => {
                                root.cancelAdd();
                                event.accepted = true;
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !nameInput.text
                            text: qsTr("What's on %1?").arg(Time.locale.toString(root.composeDate, "ddd d MMM"))
                            color: Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.6)
                            font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
                        }
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "close"
                        padding: Tokens.padding.extraSmall
                        onClicked: root.cancelAdd()
                    }

                    IconButton {
                        type: IconButton.Filled
                        isRound: true
                        icon: "check"
                        padding: Tokens.padding.extraSmall
                        disabled: !nameInput.text.trim()
                        onClicked: root.commitAdd()
                    }
                }
            }
        }

        Repeater {
            model: root.upcomingRows

            UpcomingRow {}
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.padding.extraSmall
            visible: !Chrono.dayHintSeen && Countdowns.upcoming.length === 0 && !Countdowns.adding
            text: qsTr("Tip: click a day to see its events")
            color: Colours.palette.m3outline
            font.pointSize: Tokens.font.label.medium.pointSize * root.fontScale
        }
    }


    WheelHandler {
        property real acc

        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        onWheel: event => {
            acc += event.angleDelta.y;
            if (Math.abs(acc) >= 120) {
                root.go(acc > 0 ? -1 : 1);
                acc = 0;
            }
        }
    }


    TapHandler {
        acceptedButtons: Qt.MiddleButton
        onTapped: root.goToday()
    }

    component UpcomingRow: StyledRect {
        id: row

        required property var modelData
        readonly property bool mine: modelData.kind === "countdown"
        readonly property int idx: root.gridIndexOf(modelData.key)
        readonly property real progress: {
            void Time.minutes;
            return row.mine ? Countdowns.progress({ date: row.modelData.key, created: row.modelData.created }) : 0;
        }

        Layout.fillWidth: true
        implicitHeight: rowContent.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.large
        color: rowHover.hovered || (idx >= 0 && root.hovered === idx) ? Colours.tPalette.m3surfaceContainerHighest : mine ? Colours.tPalette.m3surfaceContainerHigh : "transparent"

        HoverHandler {
            id: rowHover

            onHoveredChanged: {
                if (hovered && row.idx >= 0)
                    root.hovered = row.idx;
                else if (!hovered && root.hovered === row.idx)
                    root.hovered = -1;
            }
        }

        RowLayout {
            id: rowContent

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.small
            spacing: Tokens.spacing.medium

            DateBadge {
                dateKey: row.modelData.key
                fill: row.mine ? Colours.palette.m3primaryContainer : Colours.palette.m3tertiaryContainer
                ink: row.mine ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onTertiaryContainer
                showDays: true
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: row.modelData.name
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Medium).build()
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: {
                        const d = new Date(row.modelData.key + "T00:00:00");
                        const when = Time.locale.toString(d, "dddd d MMMM");
                        return row.mine ? when : qsTr("%1 · Public holiday").arg(when);
                    }
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                }

                // Progress since it was added, as a short pill.
                StyledRect {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.padding.extraSmall
                    visible: row.mine
                    implicitHeight: 3
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.m3primary, 0.18)

                    StyledRect {
                        width: parent.width * row.progress
                        height: parent.height
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary
                    }
                }
            }

            IconButton {
                visible: row.mine
                opacity: rowHover.hovered ? 1 : 0
                type: IconButton.Text
                isRound: true
                icon: "close"
                padding: Tokens.padding.extraSmall
                onClicked: Countdowns.remove(row.modelData.id)

                Behavior on opacity {
                    Anim {
                        type: Anim.FastEffects
                    }
                }
            }
        }
    }

    component DateBadge: StyledRect {
        id: badge

        required property string dateKey
        required property color fill
        required property color ink
        required property bool showDays
        readonly property int daysLeft: Countdowns.daysUntil(dateKey)
        readonly property date day: new Date(dateKey + "T00:00:00")

        implicitWidth: Tokens.padding.large * 3.5
        implicitHeight: implicitWidth
        radius: Tokens.rounding.large
        color: fill

        ColumnLayout {
            anchors.centerIn: parent
            spacing: -2
            visible: !(badge.showDays && badge.daysLeft === 0)

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: !badge.showDays ? badge.day.getDate() : badge.daysLeft >= 1000 ? Math.round(badge.daysLeft / 365) : badge.daysLeft
                color: badge.ink
                font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: !badge.showDays ? Time.locale.toString(badge.day, "MMM") : badge.daysLeft >= 1000 ? qsTr("years") : badge.daysLeft === 1 ? qsTr("day") : qsTr("days")
                color: badge.ink
                font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
            }
        }

        MaterialIcon {
            anchors.centerIn: parent
            visible: badge.showDays && badge.daysLeft === 0
            text: "celebration"
            color: badge.ink
            fill: 1
            fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
        }
    }
}
