pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services
import qs.components.misc
import qs.services

Singleton {
    id: root

    readonly property list<Monitor> monitors: variants.instances // qmllint disable incompatible-type
    property bool appleDisplayPresent: false

    /// KWin resets a panel to full brightness after a colour or mode change, and the watcher
    /// then reports that value back as if someone had set it. Hand the screens their own
    /// brightness again once the change has settled, so a layout change does not silently
    /// undo the brightness the user chose.
    function reassertBrightness(): void {
        for (const monitor of root.monitors)
            monitor.scheduleReassert();
    }

    function getMonitorForScreen(screen: ShellScreen): var {
        return monitors.find(m => m.modelData === screen); // qmllint disable missing-property
    }

    function getMonitor(query: string): var {
        if (query === "active") {
            return monitors.find(m => Kwin.monitorFor(m.modelData)?.focused); // qmllint disable missing-property
        }

        if (query.startsWith("model:")) {
            const model = query.slice(6);
            return monitors.find(m => m.modelData.model === model); // qmllint disable missing-property
        }

        if (query.startsWith("serial:")) {
            const serial = query.slice(7);
            return monitors.find(m => m.modelData.serialNumber === serial); // qmllint disable missing-property
        }

        if (query.startsWith("id:")) {
            const id = parseInt(query.slice(3), 10);
            return monitors.find(m => Kwin.monitorFor(m.modelData)?.id === id); // qmllint disable missing-property
        }

        return monitors.find(m => m.modelData.name === query); // qmllint disable missing-property
    }

    function increaseBrightness(): void {
        getMonitor("active")?.stepBrightness(GlobalConfig.services.brightnessIncrement);
    }

    function decreaseBrightness(): void {
        getMonitor("active")?.stepBrightness(-GlobalConfig.services.brightnessIncrement);
    }

    Variants {
        id: variants

        model: Quickshell.screens

        Monitor {}
    }

    Process {
        running: true
        command: ["sh", "-c", "asdbctl get"]
        stdout: StdioCollector {
            onStreamFinished: root.appleDisplayPresent = text.trim().length > 0
        }
    }

    Connections {
        target: BrightnessWatcher

        function onBrightnessChanged(outputName: string, value: real): void {
            const monitor = root.getMonitor(outputName);
            if (monitor && !monitor.reasserting && monitor.brightness !== value) {
                monitor.brightness = value;
            }
        }

        function onDimmingChanged(outputName: string, value: real): void {
            const monitor = root.getMonitor(outputName);
            if (monitor && monitor.dimming !== value) {
                monitor.dimming = value;
            }
        }
    }

    Connections {
        target: Displays

        function onLayoutApplied(): void {
            root.reassertBrightness();
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessUp"
        description: qsTr("Increase brightness")
        onPressed: root.increaseBrightness()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "brightnessDown"
        description: qsTr("Decrease brightness")
        onPressed: root.decreaseBrightness()
    }

    IpcHandler {
        function get(): real {
            return getFor("active");
        }

        function getFor(query: string): real {
            return root.getMonitor(query)?.brightness ?? -1;
        }

        function getDimming(): real {
            return getDimmingFor("active");
        }

        function getDimmingFor(query: string): real {
            return root.getMonitor(query)?.dimming ?? -1;
        }

        function set(value: string): string {
            return setFor("active", value);
        }

        function setFor(query: string, value: string): string {
            const monitor = root.getMonitor(query);
            if (!monitor)
                return "Invalid monitor: " + query;

            const current = monitor.effectiveBrightness;
            let targetBrightness;
            if (value.endsWith("%-")) {
                const percent = parseFloat(value.slice(0, -2));
                targetBrightness = current - (percent / 100);
            } else if (value.startsWith("+") && value.endsWith("%")) {
                const percent = parseFloat(value.slice(1, -1));
                targetBrightness = current + (percent / 100);
            } else if (value.endsWith("%")) {
                const percent = parseFloat(value.slice(0, -1));
                targetBrightness = percent / 100;
            } else if (value.startsWith("+")) {
                const increment = parseFloat(value.slice(1));
                targetBrightness = current + increment;
            } else if (value.endsWith("-")) {
                const decrement = parseFloat(value.slice(0, -1));
                targetBrightness = current - decrement;
            } else if (value.includes("%") || value.includes("-") || value.includes("+")) {
                return `Invalid brightness format: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;
            } else {
                targetBrightness = parseFloat(value);
            }

            if (isNaN(targetBrightness))
                return `Failed to parse value: ${value}\nExpected: 0.1, +0.1, 0.1-, 10%, +10%, 10%-`;

            monitor.setBrightness(targetBrightness);

            return `Set monitor ${monitor.modelData.name} brightness to ${+monitor.brightness.toFixed(2)}`;
        }

        target: "brightness"
    }

    component Monitor: QtObject {
        id: monitor

        required property ShellScreen modelData
        readonly property bool isAppleDisplay: root.appleDisplayPresent && modelData.model.startsWith("StudioDisplay")
        property real brightness: 1.0
        property real dimming: 1.0
        readonly property real effectiveBrightness: brightness * dimming
        property bool reasserting: false
        property int reassertSteps: 0

        readonly property Process readProc: Process {
            stdout: StdioCollector {
                onStreamFinished: {
                    const val = parseInt(text.trim());
                    monitor.brightness = val / 101;
                }
            }
        }

        readonly property real reassertNudge: 0.01

        readonly property Timer reassertTimer: Timer {
            interval: 400
            onTriggered: {
                const settling = monitor.reassertSteps <= 1;
                const target = monitor.brightness;
                const value = settling ? target : (target >= 1 ? target - monitor.reassertNudge : target + monitor.reassertNudge);

                monitor.writeBrightness(value);

                monitor.reassertSteps -= 1;

                if (settling) {
                    monitor.reasserting = false;
                    return;
                }

                monitor.reassertTimer.restart();
            }
        }

        function scheduleReassert(): void {
            reasserting = true;
            reassertSteps = 10;
            reassertTimer.restart();
        }

        function syncKwinBrightness(value: real): void {
            if (isAppleDisplay && BrightnessWatcher.brightness(modelData.name) >= 0)
                BrightnessWatcher.setBrightness(modelData.name, value);
        }

        // KWin's output management handles DDC/CI panels too (PowerDevil publishes them
        // through kde_external_brightness_v1), so the same path serves every display.
        function writeBrightness(value: real): void {
            if (!isAppleDisplay) {
                BrightnessWatcher.setBrightness(modelData.name, value);
                return;
            }

            syncKwinBrightness(value);
            Quickshell.execDetached(["asdbctl", "set", Math.round(value * 100)]);
        }

        function stepBrightness(delta: real): void {
            setBrightness(effectiveBrightness + delta);
        }

        function setBrightness(value: real): void {
            value = Math.max(0, Math.min(1, value));
            const rounded = Math.round(value * 100);
            const wasDimmed = dimming < 1;

            if (wasDimmed)
                dimming = 1;

            if (!wasDimmed && Math.round(brightness * 100) === rounded) {
                syncKwinBrightness(rounded / 100);
                return;
            }

            brightness = value;
            writeBrightness(value);
        }

        function initBrightness(): void {
            const dim = BrightnessWatcher.dimming(modelData.name);
            if (dim >= 0.0)
                monitor.dimming = dim;

            if (isAppleDisplay) {
                readProc.command = ["asdbctl", "get"];
                readProc.running = true;
                return;
            }

            const val = BrightnessWatcher.brightness(modelData.name);
            if (val >= 0.0)
                monitor.brightness = val;
        }

        Component.onCompleted: initBrightness()
    }
}
