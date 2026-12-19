pragma ComponentBehavior: Bound

import ".."
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

DesktopWidget {
    id: root

    readonly property bool showEvents: cfg.showEvents
    readonly property bool agenda: root.showEvents && root.width > root.height * 1.25
    readonly property real monthWidth: root.agenda ? root.width * 0.55 : root.width
    readonly property real fontScale: root.fittedScale(root.monthWidth, root.height, month.naturalWidth, month.naturalHeight)

    property date viewDate: new Date()
    property date selectedDate: new Date()
    property date previousToday

    readonly property var selectedEvents: CalendarEvents.eventsOn(root.selectedDate)
    readonly property string agendaHint: {
        if (!CalendarEvents.configured)
            return qsTr("No calendars yet");
        if (CalendarEvents.errors.length > 0)
            return qsTr("Could not read %1").arg(CalendarEvents.errors[0].source);
        return qsTr("No events");
    }

    function shiftMonth(delta: int): void {
        root.viewDate = new Date(root.viewDate.getFullYear(), root.viewDate.getMonth() + delta, 1);
    }

    function pick(date: date): void {
        root.selectedDate = new Date(date.getFullYear(), date.getMonth(), date.getDate());
        if (date.getMonth() !== root.viewDate.getMonth() || date.getFullYear() !== root.viewDate.getFullYear())
            root.viewDate = new Date(date.getFullYear(), date.getMonth(), 1);
    }

    function eventTime(event: var): string {
        if (event.allDay)
            return qsTr("All day");
        return Time.clockTime(event.start);
    }

    function isSameDay(a: date, b: date): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    function fittedScale(width: real, height: real, naturalWidth: real, naturalHeight: real): real {
        const fit = Math.min(height / naturalHeight, width / naturalWidth);
        return Math.max(0.6, Math.min(1.25, fit));
    }

    Component.onCompleted: {
        root.previousToday = Time.date;
        CalendarEvents.refresh();
    }

    Connections {
        function onDateChanged(): void {
            const now = Time.date;
            const previous = root.previousToday;
            if (root.isSameDay(now, previous))
                return;
            if (root.isSameDay(root.selectedDate, previous)) {
                root.selectedDate = now;
                if (root.viewDate.getFullYear() === previous.getFullYear() && root.viewDate.getMonth() === previous.getMonth())
                    root.viewDate = now;
            }
            root.previousToday = now;
        }

        target: Time
    }

    WheelHandler {
        acceptedModifiers: Qt.NoModifier
        onWheel: event => root.shiftMonth(event.angleDelta.y > 0 ? -1 : 1)
    }

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.large

        CalendarMonth {
            id: month

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: root.agenda ? Math.min(root.monthWidth, month.naturalWidth * root.fontScale) : 0
            Layout.preferredWidth: root.monthWidth

            viewDate: root.viewDate
            highlightedDate: root.selectedDate
            selectable: true
            fontScale: root.fontScale
            scaleOffset: root.fontScale

            onMonthShifted: delta => root.shiftMonth(delta)
            onTodayRequested: root.viewDate = new Date()
            onDayClicked: date => root.pick(date)
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: root.agenda
            spacing: Tokens.spacing.small

            StyledText {
                Layout.fillWidth: true
                text: root.selectedDate.toLocaleDateString(Time.locale, "ddd d MMM")
                color: Colours.palette.m3primary
                font: Tokens.font.title.small
                elide: Text.ElideRight
            }

            Flickable {
                id: agendaScroll

                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: width
                contentHeight: agendaColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: StyledScrollBar {
                    flickable: agendaScroll
                }

                ColumnLayout {
                    id: agendaColumn

                    width: agendaScroll.width
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.selectedEvents.length === 0
                        text: root.agendaHint
                        color: Colours.palette.m3outline
                        font: Tokens.font.body.small
                        wrapMode: Text.Wrap
                    }

                    Repeater {
                        model: root.selectedEvents

                        RowLayout {
                            id: eventRow

                            required property var modelData

                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            StyledRect {
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: Tokens.padding.extraSmall
                                implicitWidth: 6
                                implicitHeight: 6
                                radius: Tokens.rounding.full
                                color: Colours.palette.m3primary
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: eventRow.modelData.summary
                                    font: Tokens.font.body.small
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.eventTime(eventRow.modelData)
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}