pragma Singleton

import QtQuick

QtObject {
    id: root

    // Bar widgets declared by plugins through their metadata.json `barWidgets`
    // field. Each entry is normalised to:
    // { id, name, icon, defaultZone, available, unavailableText, componentUrl,
    //   popoutUrl, pluginId }
    property var widgets: []

    // Counts the changes to the list. A surface built from a widget's manifest - the bar's
    // loader for it - watches this to be built again when the plugin behind it is loaded.
    property int revision: 0

    readonly property var byId: {
        const map = {};
        for (const widget of root.widgets)
            map[widget.id] = widget;
        return map;
    }

    function widget(id: string): var {
        return root.byId[id] ?? null;
    }

    function isKnown(id: string): bool {
        return root.byId[id] !== undefined;
    }

    // Replaces every widget previously registered by this plugin, so a reload
    // never leaves stale components behind.
    function register(pluginId: string, specs: var): void {
        const next = root.widgets.filter(widget => widget.pluginId !== pluginId);
        for (const spec of (specs ?? []))
            next.push(Object.assign({ pluginId: pluginId }, spec));
        root.widgets = next;
        root.revision++;
    }

    function unregister(pluginId: string): void {
        const next = root.widgets.filter(widget => widget.pluginId !== pluginId);
        // A plugin that registered nothing has nothing to take away, and the bar's widgets are
        // not built again for a change that did not happen to them.
        if (next.length === root.widgets.length)
            return;
        root.widgets = next;
        root.revision++;
    }

    function clear(): void {
        root.widgets = [];
        root.revision++;
    }
}
