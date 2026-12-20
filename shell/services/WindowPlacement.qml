pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property string storagePath: `${Paths.state}/window-placement.json`
    readonly property string scriptPath: `${Paths.state}/window-placement.js`

    property var placements: ({})
    property var _saved: ({})
    property string _lastSignature: ""
    property bool _restoring: false
    property bool _pendingRestore: false

    readonly property string signature: root.signatureFor(Quickshell.screens.map(s => s.name))

    function signatureFor(names: var): string {
        return [...names].sort().join(",");
    }

    function hasOutput(name: string): bool {
        return !!name && Quickshell.screens.some(s => s.name === name);
    }

    function indexWindows(windows: var): var {
        const counts = ({});
        const result = [];
        for (const win of windows || []) {
            const cls = String(win?.class ?? "");
            const title = String(win?.title ?? "");
            const key = `${cls}\u0001${title}`;
            const idx = counts[key] ?? 0;
            counts[key] = idx + 1;
            result.push({ win: win, identity: `${key}\u0001${idx}` });
        }
        return result;
    }

    function rememberCurrent(): void {
        if (root._restoring || root._pendingRestore || !GlobalConfig.general.rememberWindowLocations)
            return;
        const map = ({});
        for (const entry of root.indexWindows(Kwin.windowList)) {
            const win = entry.win;
            if (!win || win.minimized || !root.hasOutput(win.output))
                continue;
            map[entry.identity] = {
                x: Math.round(win.x),
                y: Math.round(win.y),
                width: Math.round(win.width),
                height: Math.round(win.height),
                output: String(win.output ?? "")
            };
        }
        root._saved = map;
    }

    function store(): void {
        if (root._pendingRestore || !GlobalConfig.general.rememberWindowLocations)
            return;
        root.placements[root.signature] = root._saved;
        storeFile.setText(JSON.stringify(root.placements));
    }

    function restoreSaved(): void {
        root._pendingRestore = false;
        if (!GlobalConfig.general.rememberWindowLocations)
            return;
        const saved = root.placements[root.signature];
        if (!saved)
            return;

        const lines = [];
        for (const entry of root.indexWindows(Kwin.windowList)) {
            const target = saved[entry.identity];
            const win = entry.win;
            if (!target || !win || win.minimized || !root.hasOutput(target.output))
                continue;
            if (Math.abs(win.x - target.x) <= 1 && Math.abs(win.y - target.y) <= 1 && Math.abs(win.width - target.width) <= 1 && Math.abs(win.height - target.height) <= 1)
                continue;
            lines.push(`apply(${JSON.stringify(String(win.title ?? ""))}, ${JSON.stringify(String(win.class ?? ""))}, ${Math.round(target.x)}, ${Math.round(target.y)}, ${Math.round(target.width)}, ${Math.round(target.height)});`);
        }
        if (lines.length === 0)
            return;

        const body = `function apply(caption, cls, x, y, w, h) {
    const list = workspace.windowList();
    for (let i = 0; i < list.length; i++) {
        const win = list[i];
        if (win.caption !== caption || win.resourceClass !== cls)
            continue;
        const g = Object.assign({}, win.frameGeometry);
        g.x = x;
        g.y = y;
        g.width = w;
        g.height = h;
        win.frameGeometry = g;
        break;
    }
}
${lines.join("\n")}
`;
        root._restoring = true;
        root.runKwinScript(body);
    }

    function minimizeDisconnected(previous: string): void {
        const saved = root.placements[previous] ?? root._saved;
        if (!saved)
            return;
        for (const entry of root.indexWindows(Kwin.windowList)) {
            const target = saved[entry.identity];
            const win = entry.win;
            if (!target || !win || win.minimized)
                continue;
            if (root.hasOutput(target.output))
                continue;
            Kwin.minimizeWindow(String(win.address ?? ""));
        }
    }

    function runKwinScript(body: string): void {
        runScript.command = ["sh", "-c", "printf '%s' \"$1\" > \"$2\" && qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript \"$2\" && qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start", "sh", body, root.scriptPath];
        runScript.running = false;
        runScript.running = true;
    }

    onSignatureChanged: {
        if (root._lastSignature.length > 0 && root._lastSignature !== root.signature) {
            const previous = root._lastSignature;
            root._lastSignature = root.signature;
            if (GlobalConfig.general.minimizeOnMonitorDisconnect)
                root.minimizeDisconnected(previous);
            root._pendingRestore = true;
            settleTimer.restart();
        }
        root._lastSignature = root.signature;
    }

    Component.onCompleted: {
        root._lastSignature = root.signature;
    }

    Connections {
        function onWindowListChanged(): void {
            root.rememberCurrent();
            saveDebounce.restart();
        }

        target: Kwin
    }

    Timer {
        id: saveDebounce

        interval: 600
        onTriggered: root.store()
    }

    Timer {
        id: settleTimer

        interval: 1200
        repeat: false

        onTriggered: root.restoreSaved()
    }

    FileView {
        id: storeFile

        path: root.storagePath
        printErrors: false
        onLoaded: {
            try {
                root.placements = JSON.parse(text()) ?? {};
            } catch (e) {
                root.placements = {};
            }
        }
        onLoadFailed: root.placements = {}
    }

    Process {
        id: runScript

        onExited: root._restoring = false
    }
}