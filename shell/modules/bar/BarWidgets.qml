pragma Singleton

import QtQuick
import Caelestia.Config
import qs.services
import "../../services/trayplacement.js" as Placement

QtObject {
    id: root

    readonly property real rawScale: !isNaN(Config.bar.scale) ? Config.bar.scale : 1.0
    readonly property real barScale: rawScale < 1.0 ? Math.sqrt(Math.max(0.1, rawScale)) : rawScale
    readonly property int barThickness: Math.round(Tokens.sizes.bar.innerWidth * barScale)

    readonly property list<var> widgets: [
        { id: "logo", zone: "left" },
        { id: "workspaces", zone: "left" },
        { id: "appmenu", zone: "left" },
        { id: "greeter", zone: "left" },
        { id: "dock", zone: "middle" },
        { id: "tray", zone: "right" },
        { id: "updateIndicator", zone: "right" },
        { id: "github", zone: "right" },
        { id: "media", zone: "right" },
        { id: "clock", zone: "right" },
        { id: "statusIcons", zone: "right" },
        { id: "perfCpu", zone: "right" },
        { id: "perfMemory", zone: "right" },
        { id: "perfStorage", zone: "right" },
        { id: "perfNetwork", zone: "right" },
        { id: "perfGpu", zone: "right" },
        { id: "perfBattery", zone: "right" },
        { id: "power", zone: "right" },
        { id: "performance", zone: "right" },
        { id: "weather", zone: "right" },
        { id: "shortcuts", zone: "right" },
        { id: "screencapture", zone: "right" },
        { id: "keepawake", zone: "right" }
    ]

    // A plugin cannot shadow a built-in id: the built-in keeps its slot.
    readonly property var allWidgets: {
        const taken = {};
        for (const widget of root.widgets)
            taken[widget.id] = true;

        const plugins = [];
        for (const widget of BarWidgetRegistry.widgets) {
            if (!taken[widget.id])
                plugins.push({ id: widget.id, zone: widget.defaultZone ?? "right" });
        }

        return root.widgets.concat(plugins);
    }

    readonly property var byId: {
        const widgets = {};
        root.allWidgets.forEach((widget, index) => widgets[widget.id] = Object.assign({ index: index }, widget));
        return widgets;
    }

    readonly property var ids: root.allWidgets.map(widget => widget.id)

    readonly property string trayZone: Placement.TRAY_ZONE

    readonly property var overflowCache: ({})

    // The status icons are drawn one widget per icon, so that each of them can be
    // dragged into the box on its own. Which icons exist, and in what order, is the
    // `bar.statusIcons` list; a row in `bar.entries` under an icon's own id is the
    // override a drag writes, and the `statusIcons` row is the group's anchor.
    readonly property string statusIconPrefix: "statusIcon:"

    function statusIconId(id: string): string {
        return id.startsWith(root.statusIconPrefix) ? id.substring(root.statusIconPrefix.length) : "";
    }

    function statusIconActive(id: string): bool {
        switch (id) {
        case "lockStatus":
            return Kwin.capsLock || Kwin.numLock;
        case "privacy":
            return Privacy.inUse;
        case "kbLayout":
            return (Kwin.kbLayout || "").length > 0;
        case "network":
            return !Nmcli.activeEthernet || Config.bar.status.showWifi;
        case "ethernet":
            return Nmcli.activeEthernet;
        case "nightlight":
            return HyprSunset.active;
        case "peripheralBattery":
            return DeviceBatteries.batteries.length > 0;
        case "audio":
        case "microphone":
        case "bluetooth":
        case "battery":
        case "notifications":
        case "clipboard":
            return true;
        default:
            return false;
        }
    }

    function trayAbsorbsKbLayout(): bool {
        const raw = GlobalConfig.bar.entries ?? [];
        const tray = raw.find(entry => entry.id === "tray");
        if (tray && tray.enabled === false)
            return false;
        const status = raw.find(entry => entry.id === "statusIcons");
        if (status && status.enabled === false)
            return false;
        const icon = (Config.bar.statusIcons.values ?? []).find(icon => icon.id === "kbLayout");
        return icon ? icon.enabled !== false : false;
    }

    function statusIconEntries(node: var, placed: var): var {
        const raw = root.entriesOf(node);
        const overrides = {};
        for (const entry of raw) {
            const iconId = root.statusIconId(entry.id);
            if (iconId.length > 0)
                overrides[iconId] = entry;
        }
        const anchor = raw.find(entry => entry.id === "statusIcons") ?? {};
        if (anchor.enabled === false)
            return [];

        const entries = [];
        for (const icon of Config.bar.statusIcons.values ?? []) {
            if (!icon.enabled || !root.statusIconActive(icon.id))
                continue;
            if (icon.id === "kbLayout" && root.trayAbsorbsKbLayout())
                continue;
            if (placed && placed[icon.id])
                continue;
            const override = overrides[icon.id];
            entries.push({
                id: root.statusIconPrefix + icon.id,
                kind: "statusIcon",
                enabled: override ? override.enabled !== false : true,
                zone: override?.zone ?? anchor.zone ?? "right",
                inStatusPill: override?.inStatusPill !== undefined ? override.inStatusPill : true,
                systemTray: false,
                draggable: true
            });
        }
        return entries;
    }

    function trayEntry(key: string, row: var, fallbackZone: string): var {
        return {
            id: TrayRegistry.rowOf(key),
            kind: "trayItem",
            key: key,
            enabled: row.enabled !== false,
            zone: row.zone ?? fallbackZone ?? "right",
            systemTray: false,
            draggable: true
        };
    }

    function trayEntries(placed: var, zone: string): var {
        const items = TrayRegistry.barItems.filter(item => TrayRegistry.stateOfItem(item) !== "visible");
        const entries = [];
        for (const item of items) {
            const key = TrayRegistry.keyOfItem(item);
            if (placed[key])
                continue;
            entries.push(root.trayEntry(key, {}, zone));
        }
        return entries;
    }

    function viewEntries(node: var): var {
        const raw = root.entriesOf(node);
        const icons = Config.bar.statusIcons.values ?? [];
        const ownRows = {};
        for (const entry of raw) {
            const iconId = root.statusIconId(entry.id);
            const trayKey = TrayRegistry.keyOfRow(entry.id);
            if (iconId.length > 0)
                ownRows[iconId] = true;
            else if (trayKey.length > 0)
                ownRows[trayKey] = true;
        }

        const trayGroup = raw.find(entry => entry.id === "tray");
        const statusGroup = raw.find(entry => entry.id === "statusIcons");
        const trayEnabled = !trayGroup || trayGroup.enabled !== false;
        const statusEnabled = !statusGroup || statusGroup.enabled !== false;

        let anchored = false;
        const entries = [];
        for (const entry of raw) {
            const iconId = root.statusIconId(entry.id);
            const trayKey = TrayRegistry.keyOfRow(entry.id);
            if (iconId.length > 0) {
                if (iconId === "kbLayout" && root.trayAbsorbsKbLayout())
                    continue;
                const icon = icons.find(icon => icon.id === iconId);
                if (icon && icon.enabled && root.statusIconActive(iconId)) {
                    const statusZone = statusGroup?.zone ?? "right";
                    const entryZone = entry.zone ?? "right";
                    const defaultInPill = statusEnabled && entryZone === statusZone;
                    entries.push({
                        id: entry.id,
                        kind: "statusIcon",
                        enabled: entry.enabled !== false,
                        zone: entryZone,
                        inStatusPill: entry.inStatusPill !== undefined ? entry.inStatusPill : defaultInPill,
                        systemTray: false,
                        draggable: true
                    });
                }
                continue;
            }
            if (trayKey.length > 0) {
                if (!trayEnabled)
                    continue;
                const item = TrayRegistry.itemOf(trayKey);
                if (item && !TrayRegistry.isHidden(item) && TrayRegistry.stateOfItem(item) !== "visible")
                    entries.push(root.trayEntry(trayKey, entry, entry.zone ?? (trayGroup?.zone ?? "right")));
                continue;
            }
            if (entry.id === "tray") {
                entries.push(entry);
                if (entry.enabled !== false)
                    entries.push(...root.trayEntries(ownRows, entry.zone ?? "left"));
                continue;
            }
            if (entry.id === "statusIcons") {
                if (entry.enabled !== false) {
                    entries.push(entry);
                    entries.push(...root.statusIconEntries(node, ownRows));
                }
                anchored = true;
                continue;
            }
            entries.push(entry);
        }
        if (!anchored && statusEnabled && raw.some(entry => root.statusIconId(entry.id).length > 0))
            entries.push(...root.statusIconEntries(node, ownRows));
        return entries;
    }

    function widget(id: string): var {
        const known = root.byId[id];
        if (known !== undefined)
            return known;

        const iconId = root.statusIconId(id);
        if (iconId.length === 0 || !(Config.bar.statusIcons.values ?? []).some(icon => icon.id === iconId))
            return null;
        return {
            id: id,
            kind: "statusIcon",
            zone: "right",
            index: root.byId.statusIcons?.index ?? 0
        };
    }

    function isKnown(id: string): bool {
        return root.widget(id) !== null || TrayRegistry.keyOfRow(id).length > 0;
    }

    // An icon with nothing to say right now is still the user's to place: it stays in the
    // lists and appears when it has something to say.
    function saysSomething(id: string): bool {
        switch (id) {
        case "updateIndicator":
            return Config.general.checkUpdates !== false;
        case "keepawake":
            return !Config.bar.keepawake.autoHide || IdleInhibitor.enabled;
        default:
            return true;
        }
    }

    // Widgets the bar draws as one of its icons carry their own drag, so the wrapper
    // around them must not add a second gesture.
    function dragsItself(kind: string): bool {
        return kind === "statusIcon" || kind === "trayItem" || kind === "keepawake" || kind === "updateIndicator";
    }

    function entriesOf(node: var): var {
        return node.entries ?? [];
    }

    function zoneEntries(entries: var, zone: string): var {
        return (entries ?? []).filter(entry => entry.enabled
            && entry.id !== "spacer"
            && root.isKnown(entry.id)
            && (zone === "left" ? !entry.zone || entry.zone === "left" : entry.zone === zone));
    }

    // A delegate can only require a role every entry provides, so the bar hands
    // the view entries that always carry the fields a tray needs. `kind` is what
    // the delegate chooser picks on: the widget id, unless an entry says otherwise.
    function normalizedEntries(entries: var, zone: string): var {
        return (entries ?? []).map(entry => Object.assign({}, entry, {
            kind: entry.kind ?? entry.id,
            zone: entry.zone ?? zone,
            systemTray: false,
            draggable: root.isContainerAllowed(entry.id)
        }));
    }

    function isContainerAllowed(id: string): bool {
        return root.statusIconId(id).length > 0
            || TrayRegistry.keyOfRow(id).length > 0
            || id === "keepawake"
            || id === "updateIndicator";
    }

    function isInStatusPill(entry: var, hasStatusIcons: bool): bool {
        return hasStatusIcons && root.isContainerAllowed(entry.id) && entry.kind !== "trayItem" && entry.inStatusPill === true;
    }

    // A bar capsule sits inside the bar's fixed thickness. The cross-axis room the
    // content leaves is the inset the along-axis padding has to match, otherwise a
    // capsule with the same content looks wider than it is tall.
    function capsulePadding(thickness: real, contentThickness: real): int {
        if (thickness <= 0 || contentThickness <= 0)
            return 0;
        return Math.max(0, Math.round((thickness - contentThickness) / 2));
    }

    // A BarIcon fills the bar's thickness for hit testing, so its own implicit size
    // is not the space its glyph needs. A capsule asks the glyphs directly.
    function glyphThickness(repeater: var, horizontal: bool): real {
        let max = 0;
        const count = repeater?.count ?? 0;
        for (let i = 0; i < count; i++) {
            const loader = repeater.itemAt(i);
            const item = loader?.item ?? loader;
            if (!loader || !loader.visible || !item || item.visible === false)
                continue;
            const extent = horizontal ? (item.glyphHeight ?? item.implicitHeight ?? 0) : (item.glyphWidth ?? item.implicitWidth ?? 0);
            max = Math.max(max, extent);
        }
        return max;
    }

    function normalizedZoneEntries(node: var, zone: string): var {
        const entries = root.zoneEntries(root.viewEntries(node), zone);
        const hasStatusIcons = entries.some(entry => entry.id === "statusIcons");
        const model = [];
        let pushedTray = false;
        let pushedStatus = false;

        for (const entry of entries) {
            if (entry.id === "tray") {
                if (!pushedTray) {
                    model.push({ id: "tray", kind: "tray", enabled: true, zone: zone, systemTray: true, draggable: false });
                    pushedTray = true;
                }
            } else if (entry.kind === "trayItem") {
                model.push(...root.normalizedEntries([entry], zone));
            } else if (entry.id === "statusIcons") {
                if (!pushedStatus) {
                    model.push({ id: "statusIcons", kind: "statusIcons", enabled: true, zone: zone, systemTray: false, draggable: false });
                    pushedStatus = true;
                }
            } else if (root.isInStatusPill(entry, hasStatusIcons)) {
                continue;
            } else {
                model.push(...root.normalizedEntries([entry], zone));
            }
        }

        // The tray's icons that hold no row of their own stand where the tray is, unless
        // compact mode is waiting them in the box.
        if (!GlobalConfig.bar.tray.compact && zone === root.trayCellZone()) {
            const placed = {};
            for (const entry of root.viewEntries(node)) {
                const key = TrayRegistry.keyOfRow(entry.id ?? "");
                if (key.length > 0)
                    placed[key] = true;
            }
            model.push(...root.trayEntries(placed, zone));
        }
        return model;
    }

    function trayCellZone(): string {
        const tray = (GlobalConfig.bar.entries ?? []).find(entry => entry.id === "tray" && entry.enabled !== false);
        return tray ? (tray.zone ?? "right") : "right";
    }

    function statusPillEntries(node: var, zone: string): var {
        const entries = root.zoneEntries(root.viewEntries(node), zone);
        const hasStatusIcons = entries.some(entry => entry.id === "statusIcons");
        if (!hasStatusIcons)
            return [];
        return root.normalizedEntries(entries.filter(entry => root.isInStatusPill(entry, true)), zone)
            .map(entry => Object.assign(entry, { draggable: true }));
    }

    function overflowWidgets(node: var): var {
        const hidden = [];
        const cache = root.overflowCache;
        let index = 0;
        for (const entry of root.viewEntries(node)) {
            if (entry.enabled === false || entry.zone !== root.trayZone || !root.isKnown(entry.id) || entry.id === "tray" || entry.kind === "trayItem" || !root.saysSomething(entry.id))
                continue;
            const kind = entry.kind ?? entry.id;
            const reused = cache[entry.id];
            const widget = reused && reused.kind === kind ? reused : {
                id: entry.id,
                kind: kind,
                enabled: true,
                zone: root.trayZone,
                systemTray: false,
                draggable: true,
                index: index
            };
            cache[entry.id] = widget;
            hidden.push(widget);
            index++;
        }
        return hidden;
    }
}
