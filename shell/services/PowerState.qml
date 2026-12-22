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

    enum ChargeState {
        Unknown,
        Discharging,
        Charging,
        NotCharging,
        Charged,
        Full
    }

    readonly property UPowerDevice device: UPower.displayDevice
    // displayDevice can carry an empty nativePath, so the sysfs directory comes from the
    // laptop battery entry in the device list.
    readonly property UPowerDevice battery: UPower.devices.values.find(d => d.isLaptopBattery) ?? null
    readonly property bool laptop: root.device.isLaptopBattery
    readonly property bool charging: root.device.state === UPowerDeviceState.Charging

    readonly property bool pluggedIn: root.laptop && root.hasPowerInput(root.device.state)
    readonly property bool onBattery: root.laptop && !root.pluggedIn

    readonly property int chargeState: root.chargeStateFor(root.laptop, root.device.state, root.device.percentage, root.chargeLimit)

    /// The configured charge limit, or 0 when the battery is not capped. The kernel's
    /// charge_control_end_threshold wins over the driver-specific charge_stop_threshold.
    property int _chargeControlEnd: 0
    property int _chargeStop: 0
    readonly property int chargeLimit: root._chargeControlEnd || root._chargeStop
    readonly property string batterySysfsDir: root.laptop && root.battery?.nativePath ? root.sysfsBatteryDir(root.battery.nativePath) : ""

    function chargeStateFor(laptop: bool, state: int, percentage: real, limit: int): int {
        if (!laptop)
            return PowerState.Unknown;
        if (!PowerState.hasPowerInput(state))
            return PowerState.Discharging;
        if (PowerState.chargeLimitReached(percentage, limit))
            return PowerState.Charged;
        if (state === UPowerDeviceState.FullyCharged)
            return Math.round(percentage * 100) >= 100 ? PowerState.Full : PowerState.Charged;
        if (Math.round(percentage * 100) >= 100)
            return PowerState.Full;
        if (state === UPowerDeviceState.Charging)
            return PowerState.Charging;
        return PowerState.NotCharging;
    }

    /// A battery capped below full may report FullyCharged or stop at an end threshold.
    function parseChargeLimit(text: var): int {
        const value = parseInt(String(text ?? "").trim(), 10);
        return !isNaN(value) && value > 0 && value < 100 ? value : 0;
    }

    /// Reads the limit again and waits for it, so the caller sees the new value on return.
    function reloadChargeLimit(): void {
        for (const file of [chargeControlEndFile, chargeStopFile]) {
            file.reload();
            file.waitForJob();
        }
    }

    function chargeLimitReached(percentage: real, limit: int): bool {
        return limit > 0 && percentage < 1 && Math.round(percentage * 100) >= limit;
    }

    function sysfsBatteryDir(nativePath: string): string {
        if (!nativePath)
            return "";
        return nativePath.startsWith("/") ? nativePath : `/sys/class/power_supply/${nativePath}`;
    }

    /// Power is only coming in for the states the battery reports while charging or held.
    function hasPowerInput(state: int): bool {
        return state === UPowerDeviceState.Charging || state === UPowerDeviceState.FullyCharged || state === UPowerDeviceState.PendingCharge;
    }

    FileView {
        id: chargeControlEndFile

        path: root.batterySysfsDir ? `${root.batterySysfsDir}/charge_control_end_threshold` : ""
        watchChanges: true
        printErrors: false

        onLoaded: root._chargeControlEnd = root.parseChargeLimit(text())
        onLoadFailed: root._chargeControlEnd = 0
        onFileChanged: reload()
    }

    FileView {
        id: chargeStopFile

        path: root.batterySysfsDir ? `${root.batterySysfsDir}/charge_stop_threshold` : ""
        watchChanges: true
        printErrors: false

        onLoaded: root._chargeStop = root.parseChargeLimit(text())
        onLoadFailed: root._chargeStop = 0
        onFileChanged: reload()
    }

    // sysfs attributes are generally not watchable, so re-read the limit whenever the
    // battery changes state; watchChanges is only best-effort.
    Connections {
        function onStateChanged(): void {
            chargeControlEndFile.reload();
            chargeStopFile.reload();
        }

        target: root.device
    }
}
