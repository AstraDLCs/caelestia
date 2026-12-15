pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services
import qs.utils

// Opens the recovery notice once per unacknowledged record. A crash that made no change -
// the unit simply restarted the shell - never gets here: that one is a toast.
Scope {
    id: root

    property bool windowActive: false
    property bool acknowledged: false

    function open(): void {
        if (ShellHealth.needsRecoveryWindow && !root.acknowledged)
            root.windowActive = true;
    }

    function acknowledge(): void {
        root.acknowledged = true;
        root.windowActive = false;
        ShellHealth.acknowledge();
        Qt.callLater(() => CUtils.trimComponentCache());
    }

    Component.onCompleted: root.open()

    Connections {
        function onChanged(): void {
            root.open();
        }

        target: ShellHealth
    }

    IpcHandler {
        function open(): void {
            root.acknowledged = false;
            root.open();
        }

        target: "recovery"
    }

    Loader {
        id: windowLoader

        active: root.windowActive
        source: active ? Qt.resolvedUrl("RecoveryWindow.qml") : ""

        onLoaded: {
            if (item)
                item.dismissed.connect(root.acknowledge);
        }
    }
}
