pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Singleton {
    id: root

    readonly property var catalog: [
        { id: "wifi", label: qsTr("Wi-Fi"), icon: "wifi", group: qsTr("Connectivity"), defaultEnabled: true },
        { id: "bluetooth", label: qsTr("Bluetooth"), icon: "bluetooth", group: qsTr("Connectivity"), defaultEnabled: true },
        { id: "mic", label: qsTr("Microphone"), icon: "mic", group: qsTr("System"), defaultEnabled: true },
        { id: "settings", label: qsTr("Settings"), icon: "settings", group: qsTr("Tools"), defaultEnabled: true },
        { id: "shellHealth", label: qsTr("Shell health"), icon: "health_and_safety", group: qsTr("Tools"), defaultEnabled: true },
        { id: "gameMode", label: qsTr("Game mode"), icon: "gamepad", group: qsTr("System"), defaultEnabled: true },
        { id: "colorpicker", label: qsTr("Color picker"), icon: "colorize", group: qsTr("Tools"), defaultEnabled: true },
        { id: "dnd", label: qsTr("Do not disturb"), icon: "notifications_off", group: qsTr("System"), defaultEnabled: true },
        { id: "vpn", label: qsTr("VPN"), icon: "vpn_key", group: qsTr("Connectivity"), defaultEnabled: false },
        { id: "wallpaper", label: qsTr("Wallpaper"), icon: "wallpaper", group: qsTr("Tools"), defaultEnabled: true },
        { id: "hotspot", label: qsTr("Hotspot"), icon: "wifi_tethering", group: qsTr("Connectivity"), defaultEnabled: true },
        { id: "restartShell", label: qsTr("Restart shell"), icon: "restart_alt", group: qsTr("System"), defaultEnabled: true },
        { id: "pauseWallpaper", label: qsTr("Pause wallpaper"), icon: "pause", group: qsTr("System"), defaultEnabled: true },
        { id: "visualiser", label: qsTr("Audio visualizer"), icon: "equalizer", group: qsTr("System"), defaultEnabled: true },
        { id: "nightlight", label: qsTr("Night light"), icon: "bedtime", group: qsTr("System"), defaultEnabled: true },
        { id: "easyeffects", label: qsTr("EasyEffects"), icon: "graphic_eq", group: qsTr("System"), defaultEnabled: true },
        { id: "keepAwake", label: qsTr("Keep awake"), icon: "coffee", group: qsTr("System"), defaultEnabled: true },
        { id: "launcher", label: qsTr("Launcher"), icon: "apps", group: qsTr("Tools"), defaultEnabled: false },
        { id: "overview", label: qsTr("Overview"), icon: "view_array", group: qsTr("Tools"), defaultEnabled: false },
        { id: "dashboard", label: qsTr("Dashboard"), icon: "dashboard", group: qsTr("Tools"), defaultEnabled: false },
        { id: "quickShare", label: qsTr("Quick share"), icon: "near_me", group: qsTr("Connectivity"), defaultEnabled: false }
    ]

    readonly property var entries: {
        const defs = root.catalog;
        const byId = {};
        for (const def of defs)
            byId[def.id] = def;

        const stored = GlobalConfig.utilities.quickToggles ?? [];
        const seen = new Set();
        const rows = [];
        for (const item of stored) {
            const id = item?.id ?? "";
            if (!byId[id] || seen.has(id))
                continue;
            seen.add(id);
            rows.push(root.makeEntry(byId[id], item.enabled !== false));
        }
        for (const def of defs) {
            if (seen.has(def.id))
                continue;
            seen.add(def.id);
            rows.push(root.makeEntry(def, def.defaultEnabled));
        }
        return rows;
    }

    readonly property var visibleEntries: root.entries.filter(entry => entry.enabled && entry.available)
    readonly property bool isDefault: {
        const rows = root.entries;
        const defs = root.catalog;
        if (rows.length !== defs.length)
            return false;
        for (let i = 0; i < rows.length; i++) {
            if (rows[i].id !== defs[i].id || rows[i].enabled !== defs[i].defaultEnabled)
                return false;
        }
        return true;
    }

    function definitionOf(id: string): var {
        return root.catalog.find(def => def.id === id) ?? null;
    }

    function labelFor(id: string): string {
        return root.definitionOf(id)?.label ?? "";
    }

    function iconFor(id: string): string {
        return root.definitionOf(id)?.icon ?? "toggle_on";
    }

    function groupFor(id: string): string {
        return root.definitionOf(id)?.group ?? "";
    }

    function unavailableReason(id: string): string {
        switch (id) {
        case "vpn":
            return (GlobalConfig.utilities.vpn.selectedProvider ?? "").length > 0 ? "" : qsTr("No VPN provider configured");
        case "hotspot":
            return Nmcli.hotspot.supported ? "" : qsTr("Hotspot is not supported on this system");
        case "easyeffects":
            return EasyEffects.available ? "" : qsTr("EasyEffects is not installed");
        default:
            return "";
        }
    }

    function isAvailable(id: string): bool {
        return root.unavailableReason(id) === "";
    }

    function makeEntry(def: var, enabled: bool): var {
        const reason = root.unavailableReason(def.id);
        return {
            id: def.id,
            label: def.label,
            icon: def.icon,
            group: def.group,
            enabled: enabled,
            available: reason === "",
            unavailableReason: reason
        };
    }

    function sameList(a: var, b: var): bool {
        const left = a ?? [];
        const right = b ?? [];
        if (left.length !== right.length)
            return false;
        for (let i = 0; i < left.length; i++) {
            if ((left[i]?.id ?? "") !== (right[i]?.id ?? "") || (left[i]?.enabled !== false) !== (right[i]?.enabled !== false))
                return false;
        }
        return true;
    }

    function write(rows: var): void {
        const next = rows.map(row => ({
                    id: row.id,
                    enabled: row.enabled !== false
                }));
        if (root.sameList(next, GlobalConfig.utilities.quickToggles ?? []))
            return;
        GlobalConfig.utilities.quickToggles = next;
    }

    function setEnabled(id: string, enabled: bool): void {
        root.write(root.entries.map(entry => ({
                    id: entry.id,
                    enabled: entry.id === id ? enabled : entry.enabled
                })));
    }

    function move(from: int, to: int): void {
        const rows = root.entries.map(entry => ({
                    id: entry.id,
                    enabled: entry.enabled
                }));
        if (from < 0 || from >= rows.length || to < 0 || to >= rows.length || from === to)
            return;
        rows.splice(to, 0, rows.splice(from, 1)[0]);
        root.write(rows);
    }

    function moveBefore(id: string, beforeId: string): void {
        if (id === beforeId)
            return;
        const rows = root.entries.map(entry => ({
                    id: entry.id,
                    enabled: entry.enabled
                }));
        const from = rows.findIndex(entry => entry.id === id);
        if (from < 0)
            return;
        const moved = rows.splice(from, 1)[0];
        const at = rows.findIndex(entry => entry.id === beforeId);
        rows.splice(at < 0 ? rows.length : at, 0, moved);
        root.write(rows);
    }

    function reorderVisible(ids: var): void {
        const rows = root.entries.map(entry => ({
                    id: entry.id,
                    enabled: entry.enabled
                }));
        const visible = new Set(ids);
        if (visible.size === 0)
            return;
        const slots = [];
        for (let i = 0; i < rows.length; i++) {
            if (visible.has(rows[i].id))
                slots.push(i);
        }
        const ordered = [];
        for (const id of ids) {
            const row = rows.find(entry => entry.id === id);
            if (row)
                ordered.push(row);
        }
        for (let i = 0; i < slots.length && i < ordered.length; i++)
            rows[slots[i]] = ordered[i];
        root.write(rows);
    }

    function resetToDefaults(): void {
        const utilities = GlobalConfig.utilities;
        utilities.resetOption("quickToggles");
    }
}
