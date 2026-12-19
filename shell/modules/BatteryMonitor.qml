pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.services

Scope {
    id: root

    readonly property list<var> warnLevels: [...GlobalConfig.general.battery.warnLevels.values].sort((a, b) => b.level - a.level)

    property bool settled: false
    property bool pendingOnBattery: false
    property bool notifiedOnBattery: false

    function commitPowerState(): void {
        if (root.pendingOnBattery === root.notifiedOnBattery)
            return;

        root.notifiedOnBattery = root.pendingOnBattery;
        if (!root.notifiedOnBattery) {
            for (const level of root.warnLevels)
                level.warned = false;
        }

        if (!root.settled || !GlobalConfig.utilities.toasts.chargingChanged)
            return;

        if (root.notifiedOnBattery)
            Toaster.toast(qsTr("Charger unplugged"), qsTr("Battery is discharging"), "power_off");
        else
            Toaster.toast(qsTr("Charger plugged in"), qsTr("Battery is charging"), "power");
    }

    Component.onCompleted: {
        root.pendingOnBattery = PowerState.onBattery;
        root.notifiedOnBattery = PowerState.onBattery;
    }

    Timer {
        interval: 5000
        running: true
        onTriggered: root.settled = true
    }

    Timer {
        id: powerChangeTimer

        interval: 1500
        onTriggered: root.commitPowerState()
    }

    Connections {
        function onOnBatteryChanged(): void {
            root.pendingOnBattery = PowerState.onBattery;
            powerChangeTimer.restart();
        }

        target: PowerState
    }

    Connections {
        function onPercentageChanged(): void {
            if (!PowerState.onBattery)
                return;

            const p = UPower.displayDevice.percentage * 100;
            for (const level of root.warnLevels) {
                if (p <= level.level && !level.warned) {
                    level.warned = true;
                    Toaster.toast(level.title || qsTr("Battery warning"), level.message || qsTr("Battery level is low"), level.icon || "battery_android_alert", level.critical ? Toast.Error : Toast.Warning);
                }
            }
        }

        target: UPower.displayDevice
    }
}
