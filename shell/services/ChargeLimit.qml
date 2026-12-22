pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

/// Turns the battery's charge limit on and off through UPower, which does it for every
/// driver that exposes the kernel's charge thresholds or charge types, remembers the
/// choice across reboots, and lets the active session change it without a password.
/// A laptop whose kernel driver exposes neither has no limit to offer.
Singleton {
    id: root

    readonly property bool supported: PowerState.laptop && root._supported

    /// What a switch should show: the requested state while a change is in flight, and
    /// what the battery reports otherwise, so a refused change puts the switch back.
    readonly property bool enabled: root.busy ? root._requested : root._active
    /// The percentage the limit stops at, or 0 when the driver does not name one.
    readonly property int level: PowerState.chargeLimit || root._level

    property bool busy: false
    property string error: ""

    readonly property string devicePath: root.upowerDevicePath(PowerState.battery?.nativePath ?? "")

    property bool _requested: false
    property bool _supported: false
    property bool _enabled: false
    property int _level: 0
    // A limit set by another tool is in sysfs but not in UPower's own flag.
    readonly property bool _active: PowerState.chargeLimit > 0 || root._enabled

    /// UPower names a battery's object after its native path, replacing what D-Bus refuses.
    function upowerDevicePath(nativePath: string): string {
        const name = nativePath.split("/").pop();
        if (!name)
            return "";
        return "/org/freedesktop/UPower/devices/battery_" + name.replace(/[-@]/g, "_").replace(/\./g, "x").replace(/:/g, "o");
    }

    /// Reads busctl's one-JSON-object-per-line reply. A UPower too old to know the
    /// properties prints nothing, which reads as unsupported.
    function parseReply(text: string): var {
        const values = text.trim().split("\n").map(line => {
            try {
                return JSON.parse(line).data;
            } catch (e) {
                return undefined;
            }
        });
        const level = values[2];
        return {
            supported: values[0] === true,
            enabled: values[1] === true,
            level: level > 0 && level < 100 ? level : 0
        };
    }

    function refresh(): void {
        PowerState.reloadChargeLimit();
        if (root.devicePath === "" || queryProc.running)
            return;

        // Assigned here because a binding on devicePath can still hold the old path when
        // onDevicePathChanged starts the process.
        queryProc.command = ["busctl", "--system", "--json=short", "get-property", "org.freedesktop.UPower", root.devicePath, "org.freedesktop.UPower.Device", "ChargeThresholdSupported", "ChargeThresholdEnabled", "ChargeEndThreshold"];
        queryProc.running = true;
    }

    function setEnabled(enabled: bool): void {
        if (root.busy || !root.supported)
            return;

        root.error = "";
        root._requested = enabled;
        root.busy = true;
        setProc.command = ["busctl", "--system", "call", "org.freedesktop.UPower", root.devicePath, "org.freedesktop.UPower.Device", "EnableChargeThreshold", "b", String(enabled)];
        setProc.running = true;
    }

    onDevicePathChanged: root.refresh()
    Component.onCompleted: root.refresh()

    Process {
        id: queryProc

        stdout: StdioCollector {
            onStreamFinished: {
                const reply = root.parseReply(text);
                root._supported = reply.supported;
                root._enabled = reply.enabled;
                root._level = reply.level;
            }
        }
    }

    Process {
        id: setProc

        onExited: code => {
            if (code === 0)
                root._enabled = root._requested;
            else
                root.error = qsTr("The charge limit could not be changed");

            PowerState.reloadChargeLimit();
            root.busy = false;
            root.refresh();
        }
    }
}
