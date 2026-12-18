pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services

Singleton {
    id: root

    property bool enabled: true
    property int refCount: 0
    property string sortBy: "cpu"
    property int count: 5
    readonly property var all: ProcessReader.all
    readonly property int cores: ProcessReader.cores

    readonly property var processes: {
        const key = sortBy === "memory" ? "mem" : "cpu";
        return all.slice().sort((a, b) => b[key] - a[key]).slice(0, count);
    }

    function kill(pid: int): void {
        killProc.command = ["kill", String(pid)];
        killProc.running = true;
    }

    Process {
        id: killProc

        onExited: ProcessReader.sample()
    }

    Timer {
        interval: Math.max(2000, GlobalConfig.dashboard.resourceUpdateInterval)
        running: root.enabled && root.refCount > 0
        repeat: true
        triggeredOnStart: true

        onTriggered: ProcessReader.sample()
    }
}