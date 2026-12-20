pragma Singleton

import QtQuick
import Quickshell
import Caelestia as Shell
import Caelestia.Config
import Caelestia.Services

Singleton {
    id: root

    property bool background: true
    property int refCount: 0

    readonly property bool active: background || refCount > 0
    readonly property int historyLength: 30
    readonly property alias cpu: cpuHistory
    readonly property alias gpu: gpuHistory

    Shell.CircularBuffer {
        id: cpuHistory

        capacity: root.historyLength + 1
    }

    Shell.CircularBuffer {
        id: gpuHistory

        capacity: root.historyLength + 1
    }

    LazyLoader {
        active: root.active && GlobalConfig.dashboard.performance.showCpu

        ServiceRef {
            service: Cpu
        }
    }

    LazyLoader {
        active: root.active && GlobalConfig.dashboard.performance.showGpu

        ServiceRef {
            service: Gpu
        }
    }

    LazyLoader {
        active: root.background && GlobalConfig.dashboard.performance.showNetwork

        ServiceRef {
            service: NetworkUsage
        }
    }

    Connections {
        function onTicked(): void {
            if (!root.active)
                return;
            if (!isNaN(Cpu.percentage))
                cpuHistory.push(Cpu.percentage);
            if (!isNaN(Gpu.percentage))
                gpuHistory.push(Gpu.percentage);
        }

        target: ResourceTicker
    }
}
