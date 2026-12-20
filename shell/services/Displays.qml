pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property var outputs: []
    /// False when KScreen could not be asked at all: an empty list would otherwise read as
    /// "no screens" rather than "kscreen is not installed".
    property bool available: true
    property var panels: ({})

    readonly property var connected: root.outputs.filter(output => output.connected)
    readonly property var enabled: root.connected.filter(output => output.enabled)
    readonly property var ordered: root.enabled.slice().sort((a, b) => (a.priority || 0) - (b.priority || 0))
    readonly property var primary: {
        const best = root.ordered.find(output => output.priority === 1);
        return best ?? null;
    }

    readonly property var rotations: ({ 1: "none", 2: "left", 4: "inverted", 8: "right" })
    readonly property var vrrPolicies: ({ 0: "never", 1: "always", 2: "automatic" })
    readonly property var rgbRanges: ({ 0: "automatic", 1: "full", 2: "limited" })

    readonly property int revertSeconds: 10
    property int revertSecondsLeft: 0
    readonly property bool awaitingKeep: root.revertSecondsLeft > 0
    /// The settings that put the layout back; empty when nothing is provisional.
    property list<string> previousLayout: []
    property string identifyTarget: ""
    property string lockScreenDisplay: "primary"

    /// Outputs reappear before KScreen has settled their priorities, and they can come back
    /// in a different order after sleep. The signature covers the order as well as the set,
    /// because a wake can re-announce the same two outputs the other way around.
    readonly property string screenSignature: Quickshell.screens.map(s => s.name).join(",")

    signal layoutApplied

    /// HDR is offered only for a panel that advertises an HDR transfer function, so the
    /// switch is not there to be flipped on a screen that cannot show the result.
    function supportsHdr(output: var): bool {
        return root.panels[output?.name]?.hdr === true;
    }

    function outputFor(name: string): var {
        return root.outputs.find(output => output.name === name) ?? null;
    }

    function modesFor(output: var): var {
        return (output?.modes ?? []).slice().sort((a, b) => b.size.width * b.size.height - a.size.width * a.size.height || b.refreshRate - a.refreshRate);
    }

    function modeLabel(mode: var): string {
        return `${mode.size.width} x ${mode.size.height} · ${Math.round(mode.refreshRate)} Hz`;
    }

    function rotationName(rotation: int): string {
        return root.rotations[rotation] ?? "none";
    }

    function supportsVrr(output: var): bool {
        return output?.vrrPolicy !== undefined && output?.vrrPolicy !== null;
    }

    function vrrName(output: var): string {
        return root.vrrPolicies[output?.vrrPolicy] ?? "never";
    }

    function supportsRgbRange(output: var): bool {
        return output?.rgbRange !== undefined && output?.rgbRange !== null;
    }

    function rgbRangeName(output: var): string {
        return root.rgbRanges[output?.rgbRange] ?? "automatic";
    }

    function iccProfileFor(output: var): string {
        return output?.iccProfilePath ?? "";
    }

    function isPrimary(output: var): bool {
        return !!output && root.primary?.name === output.name;
    }

    function positionFor(output: var): point {
        const pos = output?.pos;
        if (!pos || pos.x === undefined || pos.y === undefined)
            return null;
        return Qt.point(pos.x, pos.y);
    }

    function mirrorOf(output: var): string {
        const sourceId = output?.replicationSource ?? 0;
        if (sourceId <= 0)
            return "none";
        const source = root.enabled.find(o => o.id === sourceId);
        return source?.name ?? "none";
    }

    function refresh(): void {
        readProcess.running = false;
        readProcess.running = true;

        panelsProcess.running = false;
        panelsProcess.running = true;
    }

    function apply(settings: list<string>): void {
        if (settings.length === 0)
            return;

        // The layout the change is about to replace is what an unanswered prompt puts back,
        // so it comes from the layout KScreen last confirmed, and stays put while a prompt is
        // still open on an earlier change.
        if (root.previousLayout.length === 0)
            root.previousLayout = root.layoutSettings();

        root.revertSecondsLeft = root.revertSeconds;
        revertTimer.restart();

        writeProcess.command = ["kscreen-doctor", ...settings];
        writeProcess.running = true;
    }

    function layoutSettings(): list<string> {
        const settings = [];
        for (const output of root.connected) {
            settings.push(`output.${output.name}.${output.enabled ? "enable" : "disable"}`);
            if (!output.enabled)
                continue;
            settings.push(`output.${output.name}.mode.${output.currentModeId}`);
            settings.push(`output.${output.name}.scale.${output.scale}`);
            settings.push(`output.${output.name}.rotation.${root.rotationName(output.rotation)}`);
            const pos = root.positionFor(output);
            if (pos)
                settings.push(`output.${output.name}.position.${pos.x},${pos.y}`);
            if (root.isPrimary(output))
                settings.push(`output.${output.name}.primary`);
            if (root.supportsHdr(output))
                settings.push(`output.${output.name}.hdr.${output.hdr ? "enable" : "disable"}`, `output.${output.name}.wcg.${output.wcg ? "enable" : "disable"}`);
            settings.push(`output.${output.name}.mirror.${root.mirrorOf(output)}`);
        }
        return settings;
    }

    function keepLayout(): void {
        revertTimer.stop();
        root.revertSecondsLeft = 0;
        root.previousLayout = [];
    }

    function revertLayout(): void {
        revertTimer.stop();
        root.revertSecondsLeft = 0;

        // A QML list property is aliased by the JS value, so clearing the property empties
        // this reference too; copy it before clearing or the revert command is always empty.
        const previous = root.previousLayout.slice();
        root.previousLayout = [];
        if (previous.length === 0)
            return;

        writeProcess.command = ["kscreen-doctor", ...previous];
        writeProcess.running = true;
    }

    function setEnabled(name: string, on: bool): void {
        root.apply([`output.${name}.${on ? "enable" : "disable"}`]);
    }

    function setMode(name: string, modeId: string): void {
        root.apply([`output.${name}.mode.${modeId}`]);
    }

    function setScale(name: string, scale: real): void {
        root.apply([`output.${name}.scale.${scale}`]);
    }

    function setRotation(name: string, rotation: int): void {
        root.apply([`output.${name}.rotation.${root.rotationName(rotation)}`]);
    }

    function setHdr(name: string, on: bool): void {
        root.apply([`output.${name}.hdr.${on ? "enable" : "disable"}`, `output.${name}.wcg.${on ? "enable" : "disable"}`]);
    }

    function setPrimary(name: string): void {
        root.apply([`output.${name}.primary`]);
    }

    function setMirror(name: string, target: string): void {
        root.apply([`output.${name}.mirror.${target || "none"}`]);
    }

    function setVrr(name: string, policy: int): void {
        root.apply([`output.${name}.vrrpolicy.${root.vrrPolicies[policy] ?? "never"}`]);
    }

    function setRgbRange(name: string, range: int): void {
        root.apply([`output.${name}.rgbrange.${root.rgbRanges[range] ?? "automatic"}`]);
    }

    function setIccProfile(name: string, path: string): void {
        root.apply([`output.${name}.iccprofile.${path || ""}`]);
    }

    function setLockScreenDisplay(value: string): void {
        root.lockScreenDisplay = value;
        lockScreenDisplayWriter.command = ["kwriteconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay", value];
        lockScreenDisplayWriter.running = true;
    }

    function readLockScreenDisplay(): void {
        lockScreenDisplayReader.running = false;
        lockScreenDisplayReader.running = true;
    }

    function lockScreenDisplayLabel(value: string): string {
        if (value === "primary")
            return qsTr("Primary display");
        if (value === "all")
            return qsTr("All displays");
        return value;
    }

    function projectionMode(): string {
        const enabledCount = root.enabled.length;
        if (enabledCount <= 1)
            return "single";
        for (const output of root.enabled) {
            if (root.mirrorOf(output) !== "none")
                return "duplicate";
        }
        return "extend";
    }

    function identifyOutput(name: string): void {
        root.identifyTarget = name;
        identifyTimer.restart();
    }

    function setProjection(mode: string): void {
        const primaryName = root.primary?.name ?? root.ordered[0]?.name ?? "";
        if (!primaryName)
            return;

        const settings = [];
        for (const output of root.connected) {
            if (mode === "extend") {
                settings.push(`output.${output.name}.enable`, `output.${output.name}.mirror.none`);
            } else if (mode === "duplicate") {
                if (output.name === primaryName)
                    settings.push(`output.${output.name}.enable`, `output.${output.name}.mirror.none`);
                else
                    settings.push(`output.${output.name}.enable`, `output.${output.name}.mirror.${primaryName}`);
            } else if (output.name === primaryName) {
                settings.push(`output.${output.name}.enable`, `output.${output.name}.mirror.none`);
            } else {
                settings.push(`output.${output.name}.disable`);
            }
        }
        root.apply(settings);
    }

    Component.onCompleted: {
        root.refresh();
        root.readLockScreenDisplay();
    }

    onScreenSignatureChanged: settleTimer.restart()

    IpcHandler {
        function identify(name: string): void { root.identifyOutput(name); }
        function projection(): string { return root.projectionMode(); }
        function setProjection(mode: string): void { root.setProjection(mode); }
        function list(): string { return root.connected.map(o => o.name).join(", "); }

        target: "displays"
    }

    Timer {
        id: identifyTimer

        interval: 2000
        repeat: false

        onTriggered: root.identifyTarget = ""
    }

    Timer {
        id: settleTimer

        interval: 1000

        onTriggered: root.refresh()
    }

    Process {
        id: readProcess

        command: ["kscreen-doctor", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.outputs = JSON.parse(text).outputs ?? [];
                    root.available = true;
                } catch (error) {
                    root.outputs = [];
                    root.available = false;
                }
            }
        }

        onExited: code => {
            if (code !== 0) {
                root.outputs = [];
                root.available = false;
            }
        }
    }

    Process {
        id: panelsProcess

        command: ["python3", Quickshell.shellPath("scripts/panel_capabilities.py")]

        stdout: StdioCollector {
            onStreamFinished: {
                let reports = [];
                try {
                    reports = JSON.parse(text);
                } catch (error) {
                    // An unreadable EDID is not an error worth a page of its own: the HDR
                    // row simply stays away, because nothing claimed the screen can do it.
                    reports = [];
                }

                const panels = {};
                for (const report of reports)
                    panels[report.output] = report;
                root.panels = panels;
            }
        }
    }

    Process {
        id: lockScreenDisplayReader

        command: ["kreadconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay"]

        stdout: StdioCollector {
            onStreamFinished: {
                const name = text.trim();
                if (name.length > 0)
                    root.lockScreenDisplay = name;
            }
        }
    }

    Process {
        id: lockScreenDisplayWriter

        onExited: code => {
            if (code !== 0)
                root.readLockScreenDisplay();
        }
    }

    Process {
        id: writeProcess

        onExited: {
            root.refresh();
            root.layoutApplied();
        }
    }

    Timer {
        id: revertTimer

        interval: 1000
        repeat: true

        onTriggered: {
            root.revertSecondsLeft -= 1;
            if (root.revertSecondsLeft <= 0)
                root.revertLayout();
        }
    }
}
