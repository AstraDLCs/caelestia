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

    // The notice is built from the ledger and the plugin list, and a floating window cannot
    // be resized once it is shown, so the notice is only built once both have loaded: the
    // layout it measures is then the layout it keeps.
    readonly property bool settled: ShellHealth.scanned && PluginLoader.loaded

    property bool windowActive: false

    function maybeOpen(): void {
        if (root.settled && ShellHealth.needsRecoveryWindow)
            root.windowActive = true;
    }

    function open(): void {
        root.windowActive = true;
    }

    function acknowledge(): void {
        root.windowActive = false;
        ShellHealth.acknowledge();
        Qt.callLater(() => CUtils.trimComponentCache());
    }

    Component.onCompleted: root.maybeOpen()

    Connections {
        function onChanged(): void {
            root.maybeOpen();
        }

        target: ShellHealth
    }

    Connections {
        function onPluginsReloaded(): void {
            root.maybeOpen();
        }

        target: PluginLoader
    }

    IpcHandler {
        function open(): void {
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
