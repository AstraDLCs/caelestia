pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

Item {
    id: root

    required property PopoutState popouts

    readonly property bool useClockTime: false
    readonly property string clockFormat: "auto"

    readonly property real widthScale: 1.4
    readonly property real lowThreshold: 0.15

    readonly property bool pluggedIn: PowerState.pluggedIn
    readonly property bool low: PowerState.onBattery && UPower.displayDevice.percentage <= lowThreshold

    readonly property color fillColour: pluggedIn ? Colours.palette.m3success : low ? Colours.palette.m3error : Colours.palette.m3secondary
    readonly property color trackColour: pluggedIn ? Colours.palette.m3successContainer : low ? Colours.palette.m3errorContainer : Colours.palette.m3secondaryContainer
    readonly property color onTrackAccent: pluggedIn ? Colours.palette.m3onSuccessContainer : low ? Colours.palette.m3onErrorContainer : Colours.palette.m3primary
    readonly property color onTrackText: pluggedIn ? Colours.palette.m3onSuccessContainer : low ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurface
    readonly property color onFillAccent: pluggedIn ? Colours.palette.m3onSuccess : low ? Colours.palette.m3onError : Colours.palette.m3primaryContainer
    readonly property color onFillText: pluggedIn ? Colours.palette.m3onSuccess : low ? Colours.palette.m3onError : Colours.palette.m3onSecondary

    readonly property real chargeWatts: Math.abs(UPower.displayDevice.changeRate)
    readonly property int pulseDuration: {
        const ratio = Math.max(0.5, Math.min(2, 20 / Math.max(1, chargeWatts)));
        return Tokens.anim.durations.expressiveSlowEffects * 3 * Math.round(ratio * 4) / 4;
    }

    readonly property string timeLabel: {
        const dev = UPower.displayDevice;
        switch (PowerState.chargeState) {
        case PowerState.Unknown:
            return "";
        case PowerState.Full:
            return qsTr("Full");
        case PowerState.Charged:
            return qsTr("Charged");
        case PowerState.NotCharging:
            return qsTr("Not charging");
        default:
            break;
        }

        const secs = PowerState.onBattery ? dev.timeToEmpty : dev.timeToFull;
        if (secs <= 0)
            return "";

        if (useClockTime) {
            const end = new Date(Date.now() + secs * 1000);
            const at = clockFormat === "auto" ? Time.clockTime(end) : end.toLocaleString(Time.locale, clockFormat === "12" ? "h:mm A" : "HH:mm");
            return (PowerState.onBattery ? qsTr("until %1") : qsTr("full at %1")).arg(at);
        }

        const h = Math.floor(secs / 3600);
        const m = Math.floor(secs / 60) % 60;
        const dur = h > 0 ? (m > 0 ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1h").arg(h)) : qsTr("%1m").arg(Math.max(1, m));
        return (PowerState.onBattery ? qsTr("%1 left") : qsTr("%1 to full")).arg(dur);
    }

    property real scaleOffset: 1.0
    property real fontScale: 1.0
    property bool _isSidebarOpen: false
    property real animPerc: UPower.displayDevice.percentage

    // PowerProfiles.degradationReason is an enum; printing it directly showed the
    // enum member name ("HighTemperature") rather than something a user reads.
    function perfDegradationToString(p: int): string {
        switch (p) {
        case PerformanceDegradationReason.HighTemperature:
            return qsTr("The device is too hot");
        case PerformanceDegradationReason.LapDetected:
            return qsTr("The device is on a lap");
        default:
            return qsTr("Unknown reason");
        }
    }

    implicitWidth: root._isSidebarOpen ? Math.max(300 * root.scaleOffset, Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) * root.scaleOffset - Tokens.padding.extraLargeIncreased) : Tokens.sizes.bar.batteryWidth * root.widthScale * root.scaleOffset
    implicitHeight: mainCol.implicitHeight

    Component.onCompleted: ChargeLimit.refresh()

    Behavior on animPerc {
        Anim {}
    }

    ColumnLayout {
        id: mainCol

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium * root.scaleOffset

        StyledClippingRect {
            id: tank

            Layout.fillWidth: true
            Layout.preferredHeight: 120 * root.scaleOffset

            color: root.trackColour
            radius: Tokens.rounding.large * root.scaleOffset

            Behavior on color {
                CAnim {
                    duration: Tokens.anim.durations.expressiveDefaultEffects
                }
            }

            TankContents {
                id: tankLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium * root.scaleOffset

                accentColour: root.onTrackAccent
                textColour: root.onTrackText

                Behavior on accentColour {
                    CAnim {
                        duration: Tokens.anim.durations.expressiveDefaultEffects
                    }
                }

                Behavior on textColour {
                    CAnim {
                        duration: Tokens.anim.durations.expressiveDefaultEffects
                    }
                }
            }

            StyledRect {
                id: fillRect

                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                implicitWidth: parent.width * root.animPerc

                color: root.fillColour
                radius: Tokens.rounding.extraSmall * root.scaleOffset
                clip: true

                Behavior on color {
                    CAnim {
                        duration: Tokens.anim.durations.expressiveDefaultEffects
                    }
                }

                Rectangle {
                    id: pulse

                    visible: PowerState.charging
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * 0.35
                    x: -width

                    gradient: Gradient {
                        orientation: Gradient.Horizontal

                        GradientStop {
                            position: 0
                            color: Qt.alpha("#ffffff", 0)
                        }

                        GradientStop {
                            position: 0.5
                            color: Qt.alpha("#ffffff", 0.22)
                        }

                        GradientStop {
                            position: 1
                            color: Qt.alpha("#ffffff", 0)
                        }
                    }

                    SequentialAnimation {
                        id: pulseAnim

                        readonly property bool shouldRun: PowerState.charging && root.visible

                        onShouldRunChanged: {
                            if (shouldRun) {
                                restart();
                            } else {
                                stop();
                                pulse.x = -pulse.width;
                            }
                        }
                        onFinished: {
                            if (shouldRun)
                                start();
                        }
                        Component.onCompleted: {
                            if (shouldRun)
                                start();
                        }

                        NumberAnimation {
                            target: pulse
                            property: "x"
                            from: -pulse.width
                            to: fillRect.width
                            duration: root.pulseDuration
                            easing: Tokens.anim.expressiveSlowEffects
                        }

                        PauseAnimation {
                            duration: Tokens.anim.durations.expressiveSlowEffects
                        }
                    }
                }

                TankContents {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: tankLayout.anchors.margins
                    width: tankLayout.width

                    accentColour: root.onFillAccent
                    textColour: root.onFillText

                    Behavior on accentColour {
                        CAnim {
                            duration: Tokens.anim.durations.expressiveDefaultEffects
                        }
                    }

                    Behavior on textColour {
                        CAnim {
                            duration: Tokens.anim.durations.expressiveDefaultEffects
                        }
                    }
                }
            }
        }

        Loader {
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true

            active: PowerProfiles.degradationReason !== PerformanceDegradationReason.None

            sourceComponent: StyledRect {
                implicitWidth: child.implicitWidth + Tokens.padding.medium * 2 * root.scaleOffset
                implicitHeight: child.implicitHeight + Tokens.padding.large * root.scaleOffset

                color: Colours.palette.m3error
                radius: Tokens.rounding.large * root.scaleOffset

                Column {
                    id: child

                    anchors.centerIn: parent

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Tokens.spacing.small * root.scaleOffset

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -font.pointSize / 10

                            text: "warning"
                            color: Colours.palette.m3onError
                            fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            // TRANSLATORS: charger or thermal warning: the battery cannot draw full power
                            text: qsTr("Performance degraded")
                            color: Colours.palette.m3onError
                            font.pointSize: Tokens.font.title.small.pointSize * root.fontScale
                        }

                        MaterialIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: -font.pointSize / 10

                            text: "warning"
                            color: Colours.palette.m3onError
                            fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                        }
                    }

                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter

                        text: root.perfDegradationToString(PowerProfiles.degradationReason)
                        color: Colours.palette.m3onError
                        font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
                    }
                }
            }
        }

        StyledRect {
            id: profiles

            property string current: {
                const p = PowerProfiles.profile;
                if (p === PowerProfile.PowerSaver)
                    return saver.icon;
                if (p === PowerProfile.Performance)
                    return perf.icon;
                return balance.icon;
            }

            Layout.alignment: Qt.AlignHCenter

            implicitWidth: saver.implicitHeight + balance.implicitHeight + perf.implicitHeight + Tokens.padding.medium * 2 * root.scaleOffset + Tokens.spacing.largeIncreased * 2 * root.scaleOffset
            implicitHeight: Math.max(saver.implicitHeight, balance.implicitHeight, perf.implicitHeight) + Tokens.padding.small * root.scaleOffset

            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.full * root.scaleOffset

            StyledRect {
                id: indicator

                color: Colours.palette.m3primary
                radius: Tokens.rounding.full * root.scaleOffset
                state: profiles.current

                states: [
                    State {
                        name: saver.icon

                        Fill {
                            item: saver
                        }
                    },
                    State {
                        name: balance.icon

                        Fill {
                            item: balance
                        }
                    },
                    State {
                        name: perf.icon

                        Fill {
                            item: perf
                        }
                    }
                ]

                transitions: Transition {
                    AnchorAnim {}
                }
            }

            Profile {
                id: saver

                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Tokens.padding.extraSmall * root.scaleOffset

                profile: PowerProfile.PowerSaver
                icon: "energy_savings_leaf"
            }

            Profile {
                id: balance

                anchors.centerIn: parent

                profile: PowerProfile.Balanced
                icon: "balance"
            }

            Profile {
                id: perf

                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Tokens.padding.extraSmall * root.scaleOffset

                profile: PowerProfile.Performance
                icon: "rocket_launch"
            }
        }

        PopoutToggleRow {
            visible: ChargeLimit.supported
            scaleOffset: root.scaleOffset
            fontScale: root.fontScale
            label: ChargeLimit.level > 0 ? qsTr("Limit charge to %1%").arg(ChargeLimit.level) : qsTr("Limit charge")
            checked: ChargeLimit.enabled
            toggle.enabled: !ChargeLimit.busy
            toggle.onToggled: ChargeLimit.setEnabled(checked)
        }

        StyledText {
            Layout.fillWidth: true
            visible: ChargeLimit.supported && text !== ""
            text: ChargeLimit.error
            color: Colours.palette.m3error
            wrapMode: Text.WordWrap
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }
    }

    component Fill: AnchorChanges {
        required property Item item

        target: indicator
        anchors.left: item.left
        anchors.right: item.right
        anchors.top: item.top
        anchors.bottom: item.bottom
    }

    component Profile: Item {
        required property string icon
        required property int profile

        implicitWidth: icon.implicitHeight + Tokens.padding.small * root.scaleOffset
        implicitHeight: icon.implicitHeight + Tokens.padding.small * root.scaleOffset

        StateLayer {
            radius: Tokens.rounding.full * root.scaleOffset
            color: profiles.current === parent.icon ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            onClicked: PowerProfiles.profile = parent.profile
        }

        MaterialIcon {
            id: icon

            anchors.centerIn: parent

            text: parent.icon
            fontStyle.pointSize: Tokens.font.icon.large.pointSize * root.fontScale
            color: profiles.current === text ? Colours.palette.m3onPrimary : Colours.palette.m3onSurfaceVariant
            fill: profiles.current === text ? 1 : 0

            Behavior on fill {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }
    }

    component TankContents: ColumnLayout {
        id: contents

        required property color accentColour
        required property color textColour

        spacing: 0

        RowLayout {
            Layout.fillWidth: true

            MaterialIcon {
                Layout.leftMargin: -Tokens.padding.extraSmall * root.scaleOffset
                text: UPower.displayDevice.isLaptopBattery ? "battery_full" : "bolt"
                color: contents.accentColour
                fontStyle.pointSize: Tokens.font.icon.large.pointSize * root.fontScale
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                Layout.maximumWidth: contents.width - Tokens.padding.large * 2 - Tokens.padding.extraSmall
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignRight
                text: root.timeLabel
                color: contents.accentColour
                font: Tokens.font.body.builders.small.weight(Font.DemiBold).scale(root.fontScale).build()
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: UPower.displayDevice.isLaptopBattery ? qsTr("Battery") : qsTr("Power")
            color: contents.textColour
            font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
        }

        Item {
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: Tokens.spacing.extraSmall * root.scaleOffset

            MaterialIcon {
                text: "bolt"
                color: contents.accentColour
                fontStyle.pointSize: Tokens.font.icon.large.pointSize * root.fontScale
                fill: 1

                scale: PowerState.charging ? 1 : 0
                opacity: PowerState.charging ? 1 : 0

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

            StyledText {
                visible: UPower.displayDevice.isLaptopBattery
                text: Strings.percentOne(UPower.displayDevice.percentage)
                color: contents.accentColour
                font.pointSize: Tokens.font.headline.medium.pointSize * root.fontScale
            }
        }
    }
}