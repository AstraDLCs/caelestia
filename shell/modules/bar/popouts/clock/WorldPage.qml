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

    property string hoveredZone: ""
    property int picked: 0
    readonly property var cities: WorldClocks.list
    readonly property var suggestions: WorldClocks.search(searchInput.text)
    readonly property int homeMinutes: Time.hours * 60 + Time.minutes
    readonly property bool full: WorldClocks.cities.length >= WorldClocks.maxCities

    property real reveal: 1
    property real fontScale: 1.0
    property real scaleOffset: 1.0

    function stage(offset: real): real {
        return Math.max(0, Math.min(1, (reveal - offset) / (1 - offset)));
    }

    function clock(h: int, m: int): string {
        const mm = m.toString().padStart(2, "0");
        if (Units.twelveHourClock) {
            const h12 = h % 12 || 12;
            return h12 + ":" + mm;
        }
        return h.toString().padStart(2, "0") + ":" + mm;
    }

    function ampm(h: int): string {
        return Units.twelveHourClock ? (h < 12 ? "am" : "pm") : "";
    }

    function fromMinutes(total: int): string {
        return clock(Math.floor(total / 60) % 24, total % 60) + ampm(Math.floor(total / 60) % 24);
    }

    function diffLabel(diff: int): string {
        if (diff === 0)
            return qsTr("Same time");
        const sign = diff > 0 ? "+" : "−";
        const a = Math.abs(diff);
        const h = Math.floor(a / 60);
        const m = a % 60;
        return m ? `${sign}${h}h ${m}m` : `${sign}${h}h`;
    }

    function dayLabel(d: int): string {
        return d === 0 ? qsTr("Today") : d === 1 ? qsTr("Tomorrow") : d === -1 ? qsTr("Yesterday") : (d > 0 ? `+${d}d` : `${d}d`);
    }

    function sunLabel(c: var): string {
        const s = c.sun;
        if (s.polar === "day")
            return qsTr("Midnight sun");
        if (s.polar === "night")
            return qsTr("Polar night");
        if (s.polar)
            return "";
        if (c.minutes < s.rise)
            return qsTr("Sunrise %1").arg(fromMinutes(s.rise));
        if (c.minutes < s.set)
            return qsTr("Sunset %1").arg(fromMinutes(s.set));
        return qsTr("Sunrise %1").arg(fromMinutes(s.rise));
    }

    function beginAdd(): void {
        if (full)
            return;
        searchInput.text = "";
        picked = 0;
        WorldClocks.adding = true;
        focusDelay.restart();
    }

    function commit(zone: string): void {
        if (zone)
            WorldClocks.add(zone);
        cancelAdd();
    }

    function cancelAdd(): void {
        WorldClocks.adding = false;
        searchInput.text = "";
    }

    onVisibleChanged: {
        if (visible) {
            reveal = 0;
            revealAnim.restart();
        }
    }
    Component.onDestruction: WorldClocks.adding = false

    spacing: Tokens.spacing.medium

    NumberAnimation {
        id: revealAnim

        target: root
        property: "reveal"
        from: 0
        to: 1
        duration: 900
        easing.type: Easing.OutCubic
    }

    Timer {
        id: focusDelay

        interval: 60
        onTriggered: searchInput.forceActiveFocus()
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.small
        spacing: Tokens.spacing.small

        StyledText {
            text: qsTr("World")
            color: Colours.palette.m3onSurface
            font: Tokens.font.title.builders.medium.size(Tokens.font.title.medium.pointSize * root.fontScale).weight(Font.Bold).build()
        }

        StyledText {
            Layout.fillWidth: true
            visible: WorldClocks.cities.length > 0
            text: qsTr("%1 of %2").arg(WorldClocks.cities.length).arg(WorldClocks.maxCities)
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.label.medium.pointSize * root.fontScale
        }

        Item {
            Layout.fillWidth: WorldClocks.cities.length === 0
        }

        IconButton {
            type: IconButton.Tonal
            isRound: true
            icon: "add_location_alt"
            padding: Tokens.padding.small
            disabled: root.full || WorldClocks.adding
            onClicked: root.beginAdd()
        }
    }

    Item {
        id: composer

        property real open: WorldClocks.adding ? 1 : 0

        Layout.fillWidth: true
        implicitHeight: searchCard.implicitHeight * Math.max(0, open)
        visible: open > 0
        clip: true

        Behavior on open {
            Anim {
                type: Anim.DefaultSpatial
            }
        }

        StyledRect {
            id: searchCard

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            implicitHeight: searchCol.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.large
            color: Colours.palette.m3primaryContainer
            scale: 0.94 + 0.06 * Math.min(1, composer.open)

            ColumnLayout {
                id: searchCol

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.small
                spacing: Tokens.spacing.extraSmall

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        Layout.leftMargin: Tokens.padding.small
                        text: "travel_explore"
                        color: Colours.palette.m3onPrimaryContainer
                        fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                    }

                    Item {
                        Layout.fillWidth: true
                        implicitHeight: searchInput.implicitHeight + Tokens.padding.small * 2

                        TextInput {
                            id: searchInput

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            color: Colours.palette.m3onPrimaryContainer
                            selectionColor: Colours.palette.m3primary
                            selectedTextColor: Colours.palette.m3onPrimary
                            font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Medium).build()
                            maximumLength: 40
                            clip: true
                            onTextChanged: root.picked = 0
                            onAccepted: root.commit(root.suggestions[root.picked]?.zone ?? "")
                            Keys.onEscapePressed: event => {
                                root.cancelAdd();
                                event.accepted = true;
                            }
                            Keys.onDownPressed: root.picked = Math.min(root.picked + 1, root.suggestions.length - 1)
                            Keys.onUpPressed: root.picked = Math.max(root.picked - 1, 0)
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !searchInput.text
                            text: qsTr("Search for a city")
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
                }

                Repeater {
                    model: root.suggestions

                    StyledRect {
                        id: sug

                        required property var modelData
                        required property int index
                        readonly property bool current: index === root.picked

                        Layout.fillWidth: true
                        implicitHeight: sugRow.implicitHeight + Tokens.padding.small * 2
                        radius: searchCard.radius - Tokens.padding.small
                        color: current ? Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.12) : "transparent"

                        RowLayout {
                            id: sugRow

                            anchors.fill: parent
                            anchors.leftMargin: Tokens.padding.medium
                            anchors.rightMargin: Tokens.padding.medium
                            spacing: Tokens.spacing.small

                            StyledText {
                                text: sug.modelData.city
                                color: Colours.palette.m3onPrimaryContainer
                                font: Tokens.font.body.builders.medium.size(Tokens.font.body.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: `${sug.modelData.region} · ${sug.modelData.cc}`
                                color: Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.7)
                                font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                            }

                            MaterialIcon {
                                visible: sug.current
                                text: "keyboard_return"
                                color: Colours.palette.m3onPrimaryContainer
                                fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                            }
                        }

                        StateLayer {
                            radius: sug.radius
                            color: Colours.palette.m3onPrimaryContainer
                            onClicked: root.commit(sug.modelData.zone)
                        }

                        HoverHandler {
                            onHoveredChanged: {
                                if (hovered)
                                    root.picked = sug.index;
                            }
                        }
                    }
                }

                StyledText {
                    Layout.leftMargin: Tokens.padding.medium
                    Layout.bottomMargin: Tokens.padding.extraSmall
                    visible: searchInput.text.trim().length > 0 && root.suggestions.length === 0
                    text: qsTr("No matching cities")
                    color: Qt.alpha(Colours.palette.m3onPrimaryContainer, 0.7)
                    font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                }
            }
        }
    }

    Item {
        id: ribbonArea

        readonly property real laneH: Tokens.padding.large * 2.2
        readonly property real barH: Tokens.padding.medium * 1.4
        readonly property real minGap: Tokens.padding.large * 3.2
        readonly property real barY: laneH
        readonly property real s: root.stage(0)

        // Markers with a lane each: above the ribbon by default, below when they'd
        // collide with the previous one above.
        readonly property var markers: {
            const all = [{
                    key: "home",
                    label: qsTr("You"),
                    minutes: root.homeMinutes,
                    home: true
                }].concat(root.cities.map(c => ({
                        key: c.zone,
                        label: c.short,
                        minutes: c.minutes,
                        home: false
                    })));
            all.sort((a, b) => a.minutes - b.minutes);
            const lastX = [-1e9, -1e9];
            for (const m of all) {
                const x = width * m.minutes / 1440;
                m.lane = x - lastX[0] >= minGap ? 0 : x - lastX[1] >= minGap ? 1 : 0;
                lastX[m.lane] = x;
            }
            return all;
        }

        Layout.fillWidth: true
        Layout.topMargin: Tokens.padding.extraSmall
        implicitHeight: laneH * 2 + barH + tickRow.implicitHeight
        visible: root.cities.length > 0
        opacity: s

        StyledRect {
            id: bar

            y: ribbonArea.barY
            width: parent.width * (0.6 + 0.4 * ribbonArea.s)
            anchors.horizontalCenter: parent.horizontalCenter
            height: ribbonArea.barH
            radius: Tokens.rounding.full

            gradient: Gradient {
                orientation: Gradient.Horizontal

                GradientStop {
                    position: 0
                    color: Colours.palette.m3surfaceContainerHighest
                }
                GradientStop {
                    position: 0.2
                    color: Colours.palette.m3surfaceContainerHighest
                }
                GradientStop {
                    position: 0.28
                    color: Colours.palette.m3tertiaryContainer
                }
                GradientStop {
                    position: 0.5
                    color: Colours.palette.m3primaryContainer
                }
                GradientStop {
                    position: 0.72
                    color: Colours.palette.m3tertiaryContainer
                }
                GradientStop {
                    position: 0.8
                    color: Colours.palette.m3surfaceContainerHighest
                }
                GradientStop {
                    position: 1
                    color: Colours.palette.m3surfaceContainerHighest
                }
            }
        }

        Item {
            id: tickRow

            y: ribbonArea.barY + ribbonArea.barH + ribbonArea.laneH
            width: parent.width
            implicitHeight: tickMetrics.height

            TextMetrics {
                id: tickMetrics

                font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                text: "00"
            }

            Repeater {
                model: [0, 6, 12, 18, 24]

                StyledText {
                    required property int modelData

                    x: Math.max(0, Math.min(tickRow.width - width, tickRow.width * modelData / 24 - width / 2))
                    text: Units.twelveHourClock ? ["12a", "6a", "12p", "6p", "12a"][modelData / 6] : modelData.toString().padStart(2, "0")
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                }
            }
        }

        Repeater {
            model: ribbonArea.markers

            Item {
                id: marker

                required property var modelData
                required property int index
                readonly property bool lit: modelData.home || root.hoveredZone === modelData.key
                readonly property bool below: modelData.lane === 1
                readonly property real s: root.stage(0.15 + index * 0.06)

                x: ribbonArea.width * modelData.minutes / 1440
                width: 0
                height: ribbonArea.height

                Behavior on x {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                StyledRect {
                    x: -width / 2
                    y: ribbonArea.barY + (ribbonArea.barH - height) / 2
                    width: ribbonArea.barH * (marker.lit ? 0.75 : 0.55)
                    height: width
                    radius: Tokens.rounding.full
                    color: marker.modelData.home ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    scale: marker.s

                    Behavior on width {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }
                }

                StyledRect {
                    x: -width / 2
                    y: marker.below ? ribbonArea.barY + ribbonArea.barH : ribbonArea.laneH * 0.55
                    width: 2
                    height: ribbonArea.laneH * 0.45
                    radius: 1
                    color: marker.lit ? (marker.modelData.home ? Colours.palette.m3primary : Colours.palette.m3secondary) : Colours.palette.m3outlineVariant
                    opacity: marker.s
                }

                StyledRect {
                    id: pill

                    x: Math.max(-marker.x, Math.min(ribbonArea.width - marker.x - width, -width / 2))
                    y: marker.below ? ribbonArea.barY + ribbonArea.barH + ribbonArea.laneH * 0.45 - Tokens.padding.extraSmall : ribbonArea.laneH * 0.55 - height + Tokens.padding.extraSmall
                    implicitWidth: pillText.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: pillText.implicitHeight + Tokens.padding.extraSmall * 2
                    radius: Tokens.rounding.full
                    color: marker.modelData.home ? Colours.palette.m3primary : marker.lit ? Colours.palette.m3secondary : Colours.palette.m3secondaryContainer
                    scale: marker.s * (marker.lit && !marker.modelData.home ? 1.1 : 1)
                    transformOrigin: marker.below ? Item.Top : Item.Bottom

                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    StyledText {
                        id: pillText

                        anchors.centerIn: parent
                        text: marker.modelData.label
                        color: marker.modelData.home ? Colours.palette.m3onPrimary : marker.lit ? Colours.palette.m3onSecondary : Colours.palette.m3onSecondaryContainer
                        font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                    }

                    HoverHandler {
                        onHoveredChanged: {
                            if (marker.modelData.home)
                                return;
                            if (hovered)
                                root.hoveredZone = marker.modelData.key;
                            else if (root.hoveredZone === marker.modelData.key)
                                root.hoveredZone = "";
                        }
                    }
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.cities.length > 0
        spacing: 2

        Repeater {
            model: root.cities

            CityCard {}
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.padding.large
        Layout.bottomMargin: Tokens.padding.large
        visible: root.cities.length === 0 && !WorldClocks.adding
        spacing: Tokens.spacing.medium

        Item {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: Tokens.padding.large * 6
            implicitHeight: implicitWidth

            Item {
                anchors.fill: parent
                rotation: (1 - root.stage(0)) * -120
                scale: 0.5 + 0.5 * root.stage(0)

                MaterialShape {
                    anchors.centerIn: parent
                    implicitSize: parent.width
                    shape: emptyHover.hovered ? MaterialShape.SoftBurst : MaterialShape.Cookie9Sided
                    color: Colours.palette.m3secondaryContainer
                    animationEasing: Tokens.anim.expressiveDefaultSpatial
                    animationDuration: Tokens.anim.durations.expressiveDefaultSpatial
                }
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: "public"
                fill: 1
                color: Colours.palette.m3onSecondaryContainer
                fontStyle.pointSize: Tokens.font.icon.large.pointSize * root.fontScale
            }

            HoverHandler {
                id: emptyHover
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("See the time anywhere")
            color: Colours.palette.m3onSurface
            font: Tokens.font.body.builders.large.size(Tokens.font.body.large.pointSize * root.fontScale).weight(Font.Medium).build()
        }

        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("Add up to %1 cities, with their sunrise and sunset").arg(WorldClocks.maxCities)
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }

        TextButton {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Tokens.padding.small
            text: qsTr("Add a city")
            font: Tokens.font.label.builders.large.size(Tokens.font.label.large.pointSize * root.fontScale).build()
            type: TextButton.Filled
            isRound: true
            onClicked: root.beginAdd()
        }
    }

    component CityCard: StyledRect {
        id: card

        required property var modelData
        required property int index
        readonly property bool lit: root.hoveredZone === modelData.zone
        readonly property real s: root.stage(0.25 + index * 0.08)
        readonly property real nudge: Tokens.padding.extraLarge
        readonly property bool first: index === 0
        readonly property bool last: index === root.cities.length - 1
        readonly property real shapeRadius: lit ? Tokens.rounding.medium : Tokens.rounding.extraSmall
        readonly property real outerRadius: Math.max(shapeRadius, Tokens.rounding.large)

        Layout.fillWidth: true
        implicitHeight: cardRow.implicitHeight + Tokens.padding.small * 2
        topLeftRadius: first ? outerRadius : shapeRadius
        topRightRadius: first ? outerRadius : shapeRadius
        bottomLeftRadius: last ? outerRadius : shapeRadius
        bottomRightRadius: last ? outerRadius : shapeRadius
        color: lit ? Colours.tPalette.m3surfaceContainerHighest : Colours.tPalette.m3surfaceContainerHigh
        opacity: s
        transform: Translate {
            y: (1 - card.s) * card.nudge
        }

        Behavior on topLeftRadius {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on topRightRadius {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on bottomLeftRadius {
            Anim {
                type: Anim.FastSpatial
            }
        }

        Behavior on bottomRightRadius {
            Anim {
                type: Anim.FastSpatial
            }
        }

        HoverHandler {
            id: cardHover

            onHoveredChanged: {
                if (hovered)
                    root.hoveredZone = card.modelData.zone;
                else if (root.hoveredZone === card.modelData.zone)
                    root.hoveredZone = "";
            }
        }

        RowLayout {
            id: cardRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.small
            spacing: Tokens.spacing.medium

            Item {
                readonly property bool removing: badgeHover.hovered
                readonly property string phase: removing ? "remove" : card.modelData.phase

                implicitWidth: Tokens.padding.large * 3.4
                implicitHeight: implicitWidth
                scale: badgeTap.pressed ? 0.85 : 1

                Behavior on scale {
                    Anim {
                        type: Anim.FastSpatial
                    }
                }

                MaterialShape {
                    anchors.centerIn: parent
                    implicitSize: parent.width
                    shape: parent.phase === "remove" ? MaterialShape.SoftBurst : parent.phase === "day" ? MaterialShape.Sunny : parent.phase === "twilight" ? MaterialShape.Arch : MaterialShape.Cookie9Sided
                    color: parent.phase === "remove" ? Colours.palette.m3errorContainer : parent.phase === "day" ? Colours.palette.m3tertiaryContainer : parent.phase === "twilight" ? Colours.palette.m3primaryContainer : Colours.palette.m3secondaryContainer
                    animationEasing: Tokens.anim.expressiveDefaultSpatial
                    animationDuration: Tokens.anim.durations.expressiveDefaultSpatial

                    Behavior on color {
                        CAnim {}
                    }
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    text: parent.phase === "remove" ? "close" : parent.phase === "day" ? "light_mode" : parent.phase === "twilight" ? "wb_twilight" : "dark_mode"
                    fill: 1
                    color: parent.phase === "remove" ? Colours.palette.m3onErrorContainer : parent.phase === "day" ? Colours.palette.m3onTertiaryContainer : parent.phase === "twilight" ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSecondaryContainer
                    fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                }

                HoverHandler {
                    id: badgeHover

                    cursorShape: Qt.PointingHandCursor
                }

                TapHandler {
                    id: badgeTap

                    onTapped: WorldClocks.remove(card.modelData.zone)
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 0
                Layout.minimumWidth: 0
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: card.modelData.city
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.builders.large.size(Tokens.font.body.large.pointSize * root.fontScale).weight(Font.Medium).build()
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledRect {
                        visible: card.modelData.dayDiff !== 0
                        implicitWidth: dayText.implicitWidth + Tokens.padding.small * 2
                        implicitHeight: dayText.implicitHeight
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3tertiaryContainer

                        StyledText {
                            id: dayText

                            anchors.centerIn: parent
                            text: root.dayLabel(card.modelData.dayDiff)
                            color: Colours.palette.m3onTertiaryContainer
                            font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).weight(Font.Bold).build()
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        text: root.diffLabel(card.modelData.diff)
                        color: Colours.palette.m3onSurfaceVariant
                        font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                    }
                }
            }

            ColumnLayout {
                spacing: -2

                Row {
                    Layout.alignment: Qt.AlignRight
                    spacing: 2

                    Digits {
                        id: cityTime

                        animate: true
                        text: root.clock(card.modelData.hours, card.modelData.mins)
                        font: Tokens.font.clock.size(24 * root.fontScale).weight(Font.Bold).build()
                        colour: card.lit ? Colours.palette.m3primary : Colours.palette.m3onSurface
                    }

                    StyledText {
                        anchors.baseline: cityTime.baseline
                        visible: text.length > 0
                        text: root.ampm(card.modelData.hours)
                        color: Colours.palette.m3onSurfaceVariant
                        font.pointSize: Tokens.font.label.medium.pointSize * root.fontScale
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignRight
                    visible: text.length > 0
                    text: root.sunLabel(card.modelData)
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: Tokens.font.label.small.pointSize * root.fontScale
                }
            }
        }
    }
}
