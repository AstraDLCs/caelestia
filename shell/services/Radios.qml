pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Caelestia.Services

/// Turning a radio on through NetworkManager or BlueZ does not clear a kernel soft block
/// (the Framework F10 key emits KEY_RFKILL, which soft-blocks Wi-Fi and Bluetooth at once).
/// Clear that block first, then ask the owning service to enable the radio.
Singleton {
    id: root

    readonly property BluetoothAdapter bluetoothAdapter: Bluetooth.defaultAdapter // qmllint disable unresolved-type
    readonly property bool bluetoothEnabled: root.bluetoothAdapter?.enabled ?? false

    property var _queue: []
    property var _active: null

    function setWifiEnabled(enabled: bool, callback: var): void {
        if (!enabled) {
            NmQt.enableWifi(false, callback);
            return;
        }
        root._enqueue("wifi", () => NmQt.enableWifi(true, callback));
    }

    function setBluetoothEnabled(enabled: bool): void {
        const adapter = Bluetooth.defaultAdapter; // qmllint disable unresolved-type
        if (!adapter)
            return;
        if (!enabled) {
            adapter.enabled = false;
            return;
        }
        if (adapter.enabled)
            return;
        root._enqueue("bluetooth", () => {
            adapter.enabled = true;
        });
    }

    function _enqueue(radio: string, next: var): void {
        root._queue = root._queue.concat([{ radio: radio, next: next }]);
        root._runNext();
    }

    function _runNext(): void {
        if (root._active !== null || root._queue.length === 0)
            return;
        const job = root._queue[0];
        root._queue = root._queue.slice(1);
        root._active = job;
        unblockProcess.command = ["rfkill", "unblock", job.radio];
        unblockProcess.running = true;
    }

    Process {
        id: unblockProcess

        onExited: {
            const job = root._active;
            root._active = null;
            if (job && typeof job.next === "function")
                job.next();
            root._runNext();
        }
    }
}
