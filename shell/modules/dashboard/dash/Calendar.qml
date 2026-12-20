pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

CustomMouseArea {
    id: root

    required property ScreenState screenState

    property date currentDate: screenState.dashboardDate
    property date previousToday
    readonly property int currMonth: currentDate.getMonth()
    readonly property int currYear: currentDate.getFullYear()

    function shiftMonth(delta: int): void {
        root.screenState.dashboardDate = new Date(root.currYear, root.currMonth + delta, 1);
    }

    function goToToday(): void {
        root.screenState.dashboardDate = new Date();
    }

    function onWheel(event: WheelEvent): void {
        if (event.angleDelta.y > 0)
            shiftMonth(-1);
        else if (event.angleDelta.y < 0)
            shiftMonth(1);
    }

    function isSameDay(a: date, b: date): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    Component.onCompleted: root.previousToday = Time.date

    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: calendar.implicitHeight + Tokens.padding.large * 2

    acceptedButtons: Qt.MiddleButton
    onClicked: root.goToToday()

    Connections {
        function onDateChanged(): void {
            const now = Time.date;
            const previous = root.previousToday;
            if (root.isSameDay(now, previous))
                return;
            if (root.currentDate.getFullYear() === previous.getFullYear() && root.currentDate.getMonth() === previous.getMonth())
                root.screenState.dashboardDate = now;
            root.previousToday = now;
        }

        target: Time
    }

    CalendarMonth {
        id: calendar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large

        viewDate: root.currentDate

        onMonthShifted: delta => root.shiftMonth(delta)
        onTodayRequested: root.goToToday()
    }
}
