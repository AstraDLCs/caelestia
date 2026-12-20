pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Services

Singleton {
    id: root

    property int refCount: 0
    property real used: 0
    property real total: 0

    readonly property real percentage: total > 0 ? used / total : 0

    function refresh(): void {
        meminfo.reload();
        const text = meminfo.text();
        if (!text)
            return;

        const total = parseInt(text.match(/SwapTotal:\s*(\d+)/)?.[1] ?? "0");
        const free = parseInt(text.match(/SwapFree:\s*(\d+)/)?.[1] ?? "0");
        root.total = total;
        root.used = Math.max(0, total - free);
    }

    onRefCountChanged: {
        if (root.refCount > 0)
            refresh();
    }

    Connections {
        function onTicked(): void {
            if (root.refCount > 0)
                root.refresh();
        }

        target: ResourceTicker
    }

    FileView {
        id: meminfo

        path: "/proc/meminfo"
    }
}
