pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Singleton {
    readonly property bool secondsWanted: GlobalConfig.bar.clock.showSeconds || GlobalConfig.dashboard.showClockSeconds

    property alias enabled: clock.enabled
    readonly property date date: clock.date
    readonly property int hours: clock.hours
    readonly property int minutes: clock.minutes
    readonly property int seconds: clock.seconds

    readonly property var locale: !GlobalConfig.general.language || GlobalConfig.general.language === "system" ? Qt.locale() : Qt.locale(GlobalConfig.general.language)

    //: Qt date pattern with the full weekday and month names, e.g. "Tuesday, December 8".
    readonly property string longDateFormat: qsTr("dddd, MMMM d")
    //: Qt date pattern with the short weekday and month names, e.g. "Tue, Dec 8".
    readonly property string shortDateFormat: qsTr("ddd, MMM d")
    //: Qt date pattern with the short month name and the day, e.g. "Dec 8".
    readonly property string dayMonthFormat: qsTr("MMM d")

    readonly property list<string> timeComponents: format(Units.twelveHourClock ? "hh:mm:A" : "hh:mm").split(":")
    readonly property string hourStr: timeComponents[0] ?? ""
    readonly property string minuteStr: timeComponents[1] ?? ""
    readonly property string amPmStr: timeComponents[2] ?? ""
    readonly property string hourShortStr: {
        if (!Units.twelveHourClock)
            return root.hourStr;
        const h = root.hours % 12;
        return String(h === 0 ? 12 : h);
    }

    function format(fmt: string): string {
        return clock.date.toLocaleString(locale, fmt);
    }

    function clockTime(when: date): string {
        return when.toLocaleString(locale, Units.twelveHourClock ? "h:mm A" : "HH:mm");
    }

    function shortDateTime(when: date): string {
        return locale.toString(when, "d MMM") + ", " + clockTime(when);
    }

    SystemClock {
        id: clock

        precision: secondsWanted ? SystemClock.Seconds : SystemClock.Minutes
    }
}
