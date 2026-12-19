pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower

/// upower's own `onBattery` is derived from the line-power devices, and on hardware whose
/// AC adapter keeps reporting itself online while the machine is plainly running off the
/// battery, that flag is wrong: this laptop drains at 2.5 W with the charger out and
/// `OnBattery` still false, which read as "plugged in, holding" and kept the low-battery
/// warnings quiet. The battery's own state is the one reading that cannot disagree with
/// what the battery is doing.
Singleton {
    id: root

    readonly property UPowerDevice device: UPower.displayDevice
    readonly property bool laptop: root.device.isLaptopBattery
    readonly property bool charging: root.device.state === UPowerDeviceState.Charging

    readonly property bool pluggedIn: root.laptop && root.hasPowerInput(root.device.state)
    readonly property bool onBattery: root.laptop && !root.pluggedIn

    /// The configured charge limit, or 0 when the battery is not capped. Firmware limits
    /// live in either sysfs attribute depending on the driver.
    property int _chargeControlEnd: 0
    property int _chargeStop: 0
    readonly property int chargeLimit: root._chargeControlEnd || root._chargeStop
    readonly property bool atChargeLimit: root.pluggedIn && root.chargeLimitReached(root.device.percentage, root.chargeLimit)

    /// A battery capped below full never reports FullyCharged; it stops at the end threshold.
    function parseChargeLimit(text: var): int {
        const value = parseInt(String(text ?? "").trim(), 10);
        return !isNaN(value) && value > 0 && value < 100 ? value : 0;
    }

    function chargeLimitReached(percentage: real, limit: int): bool {
        return limit > 0 && Math.round(percentage * 100) >= limit;
    }

    /// A battery that is not draining has power coming in, whether it is charging, holding
    /// at a charge limit or full.
    function hasPowerInput(state: int): bool {
        return state !== UPowerDeviceState.Discharging;
    }

    FileView {
        id: chargeControlEndFile

        path: root.laptop && root.device.nativePath ? `${root.device.nativePath}/charge_control_end_threshold` : ""
        watchChanges: true
        printErrors: false

        onLoaded: root._chargeControlEnd = root.parseChargeLimit(text())
        onLoadFailed: root._chargeControlEnd = 0
        onFileChanged: reload()
    }

    FileView {
        id: chargeStopFile

        path: root.laptop && root.device.nativePath ? `${root.device.nativePath}/charge_stop_threshold` : ""
        watchChanges: true
        printErrors: false

        onLoaded: root._chargeStop = root.parseChargeLimit(text())
        onLoadFailed: root._chargeStop = 0
        onFileChanged: reload()
    }

    // sysfs attributes are not reliably watchable, so re-read the limit whenever the
    // battery changes state.
    Connections {
        function onStateChanged(): void {
            chargeControlEndFile.reload();
            chargeStopFile.reload();
        }

        target: root.device
    }
}
