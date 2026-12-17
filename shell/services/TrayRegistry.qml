pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import Caelestia.Config
import qs.services
import "trayicons.js" as TrayIcons
import "trayplacement.js" as Placement

Singleton {
    id: root

    readonly property var states: [
        { value: "visible", label: qsTr("On bar"), icon: "push_pin" },
        { value: "collapsed", label: qsTr("In box"), icon: "expand_more" },
        { value: "hidden", label: qsTr("Hidden"), icon: "visibility_off" }
    ]

    readonly property string popoutPrefix: "traymenu"

    readonly property string rowPrefix: "tray:"

    property var procNames: ({})
    property var procComms: []
    property bool procRefreshPending: false

    readonly property var entries: {
        const rows = [];
        const known = new Set();
        for (const row of root.liveRows()) {
            if (known.has(row.key))
                continue;
            known.add(row.key);
            rows.push(row);
        }
        for (const key of root.configuredKeys) {
            if (known.has(key))
                continue;
            known.add(key);
            rows.push({
                key: key,
                id: "",
                title: TrayIcons.labelOf(key),
                icon: root.fallbackIcon(key),
                running: false
            });
        }
        return TrayIcons.ordered(rows, GlobalConfig.bar.tray.order).map(row => Object.assign({}, row, {
                state: root.stateOf(row.key),
                placement: Placement.trayFallback(root.stateOf(row.key), GlobalConfig.bar.tray.compact)
            }));
    }

    readonly property var liveItems: SystemTray.items.values.filter(item => item.status !== Status.Passive)

    readonly property var trayItems: root.orderedItems(root.liveItems.filter(item => !root.isHidden(item)))

    readonly property var visibleItems: root.orderedItems(root.liveItems.filter(item => root.stateOfItem(item) === "visible"))
    readonly property var boxedItems: root.liveItems.filter(item => !root.keysOf(item).some(key => root.rowedKeys[key]))
    readonly property var overflowItems: root.orderedItems(root.boxedItems.filter(item => root.waitsInBox(item)))
    readonly property var barItems: GlobalConfig.bar.tray.compact ? root.visibleItems : root.trayItems
    readonly property int overflowCount: root.overflowItems.length

    readonly property int collapsedCount: root.trayItems.filter(item => root.isCollapsed(item)).length

    readonly property var rowedKeys: {
        const keys = {};
        for (const entry of GlobalConfig.bar.entries ?? []) {
            const key = root.keyOfRow(entry.id ?? "");
            if (key.length > 0 && (entry.zone ?? "") !== Placement.TRAY_ZONE)
                keys[key] = true;
        }
        return keys;
    }

    readonly property var configuredKeys: {
        const tray = GlobalConfig.bar.tray;
        return [...new Set(tray.order.concat(tray.alwaysVisible, tray.hiddenIcons))];
    }

    function waitsInBox(item: var): bool {
        const key = root.keyOfItem(item);
        const row = (GlobalConfig.bar.entries ?? []).find(entry => (entry.id ?? "") === root.rowOf(key));
        if (row)
            return row.enabled !== false && (row.zone ?? "") === Placement.TRAY_ZONE;
        return GlobalConfig.bar.tray.compact === true && root.stateOfItem(item) === "collapsed";
    }

    function orderedItems(items: var): var {
        return TrayIcons.ordered(items.map(item => ({
            key: root.keyOfItem(item),
            item: item
        })), GlobalConfig.bar.tray.order).map(row => row.item);
    }

    function liveRows(): var {
        return SystemTray.items.values.filter(item => item.status !== Status.Passive).map(item => ({
                    key: root.keyOfItem(item),
                    id: item.id,
                    title: root.displayName(item),
                    icon: item.icon,
                    running: true
                }));
    }

    function commOfItem(item: var): string {
        if (!item)
            return "";
        if (TrayIcons.isGenericId(item.id)) {
            const label = TrayIcons.readableTitle(item.title) || TrayIcons.readableTitle(item.tooltipTitle) || item.title || item.tooltipTitle;
            return TrayIcons.commOfLabel(label, root.procComms);
        }
        return "";
    }

    function keyOfItem(item: var): string {
        const comm = root.procNames[TrayIcons.pidOf(item.id)] ?? root.commOfItem(item);
        return TrayIcons.keyOf(item.id, item.icon, comm);
    }

    function keysOf(item: var): var {
        const keys = [];
        const push = key => {
            if (key && !keys.includes(key))
                keys.push(key);
        };
        const resolved = root.keyOfItem(item);
        push(resolved);
        if (!TrayIcons.isGenericId(item.id) || resolved === item.id) {
            push(TrayIcons.keyOf(item.id, item.icon, ""));
            push(item.id);
        }
        return keys;
    }

    function displayName(item: var): string {
        if (!item)
            return "";
        return TrayIcons.readableTitle(item.title) || TrayIcons.readableTitle(item.tooltipTitle) || TrayIcons.labelOf(root.keyOfItem(item)) || item.id;
    }

    function fallbackIcon(key: string): string {
        return Quickshell.iconPath(TrayIcons.iconNameOf(key), "") || Quickshell.iconPath("application-x-executable", "");
    }

    function stateOf(key: string): string {
        const item = root.itemOf(key);
        const names = item ? root.keysOf(item) : [key];
        for (const name of names) {
            if (GlobalConfig.bar.tray.hiddenIcons.includes(name))
                return "hidden";
        }
        for (const name of names) {
            if (GlobalConfig.bar.tray.alwaysVisible.includes(name))
                return "visible";
        }
        return "collapsed";
    }

    function metaOf(state: string): var {
        return root.states.find(entry => entry.value === state) ?? root.states[1];
    }

    function stateLabel(state: string): string {
        return root.metaOf(state).label;
    }

    function stateIcon(state: string): string {
        return root.metaOf(state).icon;
    }

    function stateOfItem(item: var): string {
        for (const key of root.keysOf(item)) {
            if (GlobalConfig.bar.tray.hiddenIcons.includes(key))
                return "hidden";
        }
        for (const key of root.keysOf(item)) {
            if (GlobalConfig.bar.tray.alwaysVisible.includes(key))
                return "visible";
        }
        return "collapsed";
    }

    function isHidden(item: var): bool {
        return root.stateOfItem(item) === "hidden";
    }

    function isCollapsed(item: var): bool {
        return root.stateOfItem(item) === "collapsed";
    }

    function setState(key: string, state: string): void {
        const tray = GlobalConfig.bar.tray;
        const item = root.itemOf(key);
        const names = item ? root.keysOf(item) : [key];
        const visible = tray.alwaysVisible.filter(entry => !names.includes(entry));
        const hidden = tray.hiddenIcons.filter(entry => !names.includes(entry));
        const nextVisible = state === "visible" ? [...visible, key] : visible;
        const nextHidden = state === "hidden" ? [...hidden, key] : hidden;
        if (!TrayIcons.sameList(nextVisible, tray.alwaysVisible))
            tray.alwaysVisible = nextVisible;
        if (!TrayIcons.sameList(nextHidden, tray.hiddenIcons))
            tray.hiddenIcons = nextHidden;
    }

    function forget(key: string): void {
        const tray = GlobalConfig.bar.tray;
        const item = root.itemOf(key);
        const names = item ? root.keysOf(item) : [key];
        const prune = list => list.filter(entry => !names.includes(entry));
        tray.alwaysVisible = prune(tray.alwaysVisible);
        tray.hiddenIcons = prune(tray.hiddenIcons);
        tray.order = prune(tray.order);
    }

    function move(from: int, to: int): void {
        const keys = root.entries.map(entry => entry.key);
        if (from < 0 || from >= keys.length || to < 0 || to >= keys.length || from === to)
            return;
        keys.splice(to, 0, keys.splice(from, 1)[0]);
        GlobalConfig.bar.tray.order = keys;
    }

    function moveBy(key: string, delta: int): void {
        const keys = root.entries.map(entry => entry.key);
        const from = keys.indexOf(key);
        const to = from + delta;
        if (from < 0 || to < 0 || to >= keys.length)
            return;
        root.move(from, to);
    }

    function moveBefore(key: string, beforeKey: string): void {
        if (key === beforeKey)
            return;

        const tray = GlobalConfig.bar.tray;
        const order = [...new Set([...(tray.order ?? []), ...root.configuredKeys])].filter(entry => entry !== key);
        const at = order.indexOf(beforeKey);
        order.splice(at < 0 ? order.length : at, 0, key);
        tray.order = order;
    }

    function rowOf(key: string): string {
        return root.rowPrefix + key;
    }

    function keyOfRow(id: string): string {
        return id.startsWith(root.rowPrefix) ? id.substring(root.rowPrefix.length) : "";
    }

    function itemOf(key: string): var {
        return root.liveItems.find(item => root.keysOf(item).includes(key)) ?? null;
    }

    function rowFor(key: string): string {
        const item = root.itemOf(key);
        const names = item ? root.keysOf(item) : [key];
        const entries = GlobalConfig.bar.entries ?? [];
        for (const entry of entries) {
            const rowKey = root.keyOfRow(entry.id ?? "");
            if (rowKey.length > 0 && names.includes(rowKey))
                return entry.id;
        }
        return root.rowOf(key);
    }

    function popoutName(key: string): string {
        return `${root.popoutPrefix}${key}`;
    }

    function popoutNameOf(item: var): string {
        return `${root.popoutName(root.keyOfItem(item))}#${item.id}`;
    }

    function isTrayPopout(name: string): bool {
        return name.startsWith(root.popoutPrefix);
    }

    function refreshProcs(): void {
        if (proc.running) {
            root.procRefreshPending = true;
            return;
        }
        const items = SystemTray.items.values;
        const hasPids = items.some(item => TrayIcons.pidOf(item.id));
        const hasGeneric = items.some(item => TrayIcons.isGenericId(item.id));
        if (!hasPids && !hasGeneric)
            return;

        proc.command = hasGeneric ? ["ps", "-o", "pid=,comm="] : ["ps", "-o", "pid=,comm=", "-p", [...new Set(items.map(item => TrayIcons.pidOf(item.id)).filter(pid => pid))].join(",")];
        proc.running = true;
    }

    function migrateLegacyKeys(): void {
        const aliases = {};
        let found = false;
        for (const item of SystemTray.items.values) {
            if (TrayIcons.isGenericId(item.id))
                continue;
            const key = root.keyOfItem(item);
            if (key === item.id)
                continue;
            aliases[item.id] = key;
            found = true;
        }
        if (found)
            ConfigMigrations.migrateTrayIcons(aliases);
    }

    Component.onCompleted: {
        root.refreshProcs();
        root.migrateLegacyKeys();
    }

    onProcNamesChanged: root.migrateLegacyKeys()

    Connections {
        function onValuesChanged(): void {
            root.refreshProcs();
            root.migrateLegacyKeys();
        }

        target: SystemTray.items
    }

    Process {
        id: proc

        command: []

        stdout: StdioCollector {
            id: procOut
        }

        onExited: {
            const next = Object.assign({}, root.procNames);
            const comms = [];
            let changed = false;
            for (const line of procOut.text.trim().split("\n")) {
                const fields = line.trim().split(/\s+/);
                const pid = fields.shift() ?? "";
                const comm = fields.join(" ");
                if (!pid || !comm)
                    continue;
                if (!comms.includes(comm))
                    comms.push(comm);
                if (next[pid] === comm)
                    continue;
                next[pid] = comm;
                changed = true;
            }
            if (changed)
                root.procNames = next;
            if (!TrayIcons.sameList(comms, root.procComms))
                root.procComms = comms;
            if (root.procRefreshPending) {
                root.procRefreshPending = false;
                root.refreshProcs();
            }
        }
    }
}
