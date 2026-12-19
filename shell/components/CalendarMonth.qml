pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

ColumnLayout {
    id: root

    property date viewDate: new Date()
    property date highlightedDate
    property bool selectable: false
    property real scaleOffset: 1
    property real fontScale: 1

    readonly property int currMonth: root.viewDate.getMonth()
    readonly property int currYear: root.viewDate.getFullYear()
    readonly property date markedDate: isNaN(root.highlightedDate?.getTime() ?? NaN) ? Time.date : root.highlightedDate
    readonly property font dayNumberFont: Tokens.font.body.builders.small.size(Tokens.font.body.small.pointSize * root.fontScale).build()
    readonly property font weekdayHeaderFont: Tokens.font.body.builders.small.weight(Font.Medium).size(Tokens.font.body.small.pointSize * root.fontScale).build()
    readonly property font navIconFont: Tokens.font.icon.builders.small.weight(Font.Bold).size(Tokens.font.icon.small.pointSize * root.fontScale).build()
    readonly property font monthLabelFont: Tokens.font.title.builders.small.capitalisation(Font.Capitalize).size(Tokens.font.title.small.pointSize * root.fontScale).build()
    // MonthGrid's Basic content item is a fixed six-week grid.
    readonly property int gridRows: 6
    readonly property int weekdayCount: 7
    readonly property real gridGap: 3
    // DayOfWeekRow's Basic style leaves 6 px between and around the weekday names.
    readonly property real baseWeekdayGap: 6
    readonly property real baseWeekdayPadding: 6
    readonly property real gridSpacing: root.gridGap * root.scaleOffset
    readonly property real weekdayGap: root.baseWeekdayGap * root.scaleOffset
    readonly property real weekdayPadding: root.baseWeekdayPadding * root.scaleOffset
    readonly property real dayHeight: dayMetrics.height + Tokens.padding.small * root.scaleOffset
    readonly property real gridHeight: root.gridRows * root.dayHeight + (root.gridRows - 1) * root.gridSpacing

    // Layout size at fontScale 1, measured from the configured fonts, so a host can fit
    // the month to its card without knowing its internals.
    readonly property real naturalWidth: Math.max(root.unitNavWidth, unitWeekdayMetrics.advanceWidth + (root.weekdayCount - 1) * root.baseWeekdayGap)
    readonly property real naturalHeight: root.unitNavHeight + (unitWeekdayMetrics.height + 2 * root.baseWeekdayPadding) + root.unitGridHeight + 3 * Tokens.spacing.extraSmall
    readonly property real unitNavWidth: 2 * (unitIconMetrics.height + Tokens.padding.small * 2) + (unitTitleMetrics.advanceWidth + Tokens.padding.large * 2) + 2 * Tokens.spacing.extraSmall
    readonly property real unitNavHeight: Math.max(unitIconMetrics.height + Tokens.padding.small * 2, unitTitleMetrics.height + Tokens.padding.extraSmall * 2)
    readonly property real unitDayHeight: unitDayMetrics.height + Tokens.padding.small
    readonly property real unitGridHeight: root.gridRows * root.unitDayHeight + (root.gridRows - 1) * root.gridGap

    signal monthShifted(int delta)
    signal todayRequested()
    signal dayClicked(date date)

    function isSameDay(a: date, b: date): bool {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }

    function isMarked(date: date): bool {
        return root.isSameDay(date, root.markedDate);
    }

    function isToday(date: date): bool {
        return root.isSameDay(date, Time.date);
    }

    function isCurrentMonth(): bool {
        const now = Time.date;
        return root.currMonth === now.getMonth() && root.currYear === now.getFullYear();
    }

    function weekdayNames(): string {
        let names = "";
        for (let day = 1; day <= root.weekdayCount; day++)
            names += Time.locale.dayName(day, Locale.ShortFormat);
        return names;
    }

    function longestMonthTitle(): string {
        const year = new Date().getFullYear();
        let longest = "";
        for (let month = 0; month < 12; month++) {
            const title = `${Time.locale.standaloneMonthName(month, Locale.LongFormat)} ${year}`;
            if (title.length > longest.length)
                longest = title;
        }
        return longest;
    }

    spacing: Tokens.spacing.extraSmall * root.scaleOffset

    TextMetrics {
        id: dayMetrics

        font: root.dayNumberFont
        text: "00"
    }

    TextMetrics {
        id: unitDayMetrics

        font: Tokens.font.body.builders.small.build()
        text: "00"
    }

    TextMetrics {
        id: unitWeekdayMetrics

        font: Tokens.font.body.builders.small.weight(Font.Medium).build()
        text: root.weekdayNames()
    }

    TextMetrics {
        id: unitIconMetrics

        font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
        text: "chevron_left"
    }

    TextMetrics {
        id: unitTitleMetrics

        font: Tokens.font.title.builders.small.capitalisation(Font.Capitalize).build()
        text: root.longestMonthTitle()
    }

    CalendarMonthSlide {
        id: monthSlide

        shownDate: root.viewDate
        offset: Tokens.padding.extraLarge * root.scaleOffset
    }

    RowLayout {
        id: monthNavigationRow

        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall * root.scaleOffset

        IconButton {
            isRound: true
            icon: "chevron_left"
            type: IconButton.Text
            font: root.navIconFont
            padding: Tokens.padding.small * root.scaleOffset
            onClicked: root.monthShifted(-1)
        }

        Item {
            Layout.fillWidth: true

            implicitWidth: monthYearDisplay.implicitWidth + Tokens.padding.large * 2 * root.scaleOffset
            implicitHeight: monthYearDisplay.implicitHeight + Tokens.padding.extraSmall * 2 * root.scaleOffset

            StateLayer {
                color: Colours.palette.m3primary
                radius: pressed ? Tokens.rounding.small * root.scaleOffset : height / 2
                disabled: root.isCurrentMonth()
                onClicked: root.todayRequested()

                Behavior on radius {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            StyledText {
                id: monthYearDisplay

                opacity: monthSlide.animOpacity
                transform: Translate {
                    x: monthSlide.animTranslate
                }

                anchors.centerIn: parent
                text: grid.title
                color: Colours.palette.m3primary
                font: root.monthLabelFont
            }
        }

        IconButton {
            isRound: true
            icon: "chevron_right"
            type: IconButton.Text
            font: root.navIconFont
            padding: Tokens.padding.small * root.scaleOffset
            onClicked: root.monthShifted(1)
        }
    }

    DayOfWeekRow {
        id: daysRow

        Layout.fillWidth: true
        spacing: root.weekdayGap
        topPadding: root.weekdayPadding
        bottomPadding: root.weekdayPadding
        locale: grid.locale

        delegate: StyledText {
            required property var model

            horizontalAlignment: Text.AlignHCenter
            text: model.shortName
            font: root.weekdayHeaderFont
            color: (model.day === 0 || model.day === 6) ? Colours.palette.m3tertiary : Colours.palette.m3onSurface
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: root.gridHeight
        implicitHeight: root.gridHeight

        opacity: monthSlide.animOpacity
        transform: Translate {
            x: monthSlide.animTranslate
        }

        MonthGrid {
            id: grid

            month: root.currMonth
            year: root.currYear

            anchors.fill: parent

            spacing: root.gridSpacing
            locale: Time.locale

            delegate: Item {
                id: dayItem

                required property var model

                implicitWidth: implicitHeight
                implicitHeight: root.dayHeight

                StyledText {
                    id: text

                    anchors.centerIn: parent

                    horizontalAlignment: Text.AlignHCenter
                    text: grid.locale.toString(dayItem.model.day)
                    color: {
                        if (root.isMarked(dayItem.model.date))
                            return Colours.palette.m3onPrimary;
                        if (root.isToday(dayItem.model.date))
                            return Colours.palette.m3primary;
                        if (dayItem.model.date.getDay() === 0 || dayItem.model.date.getDay() === 6)
                            return Colours.palette.m3tertiary;

                        return Colours.palette.m3onSurfaceVariant;
                    }
                    opacity: root.isToday(dayItem.model.date) || dayItem.model.month === grid.month ? 1 : 0.4
                    font: root.dayNumberFont
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    implicitWidth: 3 * root.scaleOffset
                    implicitHeight: 3 * root.scaleOffset
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primary
                    visible: !root.isMarked(dayItem.model.date) && CalendarEvents.hasEventsOn(dayItem.model.date)
                }

                StateLayer {
                    anchors.fill: parent
                    radius: Tokens.rounding.full
                    disabled: !root.selectable
                    onClicked: root.dayClicked(dayItem.model.date)
                }
            }
        }

        MaterialShape {
            id: markedIndicator

            readonly property Item markedItem: grid.contentItem.children.find(c => root.isMarked(c.model.date)) ?? null
            property Item day

            onMarkedItemChanged: {
                if (markedItem)
                    day = markedItem;
            }

            x: day ? day.x + (day.width - implicitWidth) / 2 : 0
            y: day ? day.y + (day.height - implicitHeight) / 2 : 0

            implicitSize: day ? Math.max(day.implicitWidth, day.implicitHeight) + Tokens.padding.extraSmall * 2 * root.scaleOffset : 0
            shape: MaterialShape.Sunny

            clip: true
            color: Colours.palette.m3primary

            opacity: markedItem ? 1 : 0

            Colouriser {
                x: -markedIndicator.x
                y: -markedIndicator.y

                implicitWidth: grid.width
                implicitHeight: grid.height

                source: grid
                sourceColor: Colours.palette.m3onSurface
                colorizationColor: Colours.palette.m3onPrimary
            }

            Behavior on x {
                Anim {}
            }

            Behavior on y {
                Anim {}
            }
        }
    }
}
