pragma Singleton

import QtQuick

QtObject {
    id: root

    // Menu entries declared by plugins through their metadata.json `menuItems` field. Each
    // entry is normalised to:
    // { id, label, icon, target, action, keywords, componentUrl, pluginId, pluginName, granted }
    property var items: []

    readonly property var desktopItems: root.forTarget("desktop")
    readonly property var launcherItems: root.forTarget("launcher")

    function forTarget(target: string): var {
        return root.items.filter(item => item.target === target || item.target === "both");
    }

    function byPlugin(pluginId: string): var {
        return root.items.filter(item => item.pluginId === pluginId);
    }

    function item(id: string): var {
        for (const entry of root.items) {
            if (entry.id === id && entry.pluginId !== "")
                return entry;
        }
        return null;
    }

    function register(pluginId: string, pluginName: string, specs: var, granted: bool): void {
        const next = root.items.filter(item => item.pluginId !== pluginId);
        for (const spec of (specs ?? [])) {
            next.push(Object.assign({}, spec, {
                pluginId: pluginId,
                pluginName: pluginName,
                granted: granted
            }));
        }
        root.items = next;
    }

    function unregister(pluginId: string): void {
        root.items = root.items.filter(item => item.pluginId !== pluginId);
    }

    function clear(): void {
        root.items = [];
    }
}
