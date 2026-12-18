pragma Singleton

import QtQuick
import Caelestia.Config
import qs.services
import qs.modules.bar
import "../../services/trayplacement.js" as Placement

QtObject {
    id: root

    readonly property string trayZone: Placement.TRAY_ZONE
    readonly property bool trayIconsDirty: {
        const tray = GlobalConfig.bar.tray;
        if ((tray.hiddenIcons?.length ?? 0) > 0 || (tray.alwaysVisible?.length ?? 0) > 0 || (tray.order?.length ?? 0) > 0)
            return true;
        return (GlobalConfig.bar.entries ?? []).some(entry => TrayRegistry.keyOfRow(entry.id ?? "").length > 0);
    }

    // Every icon the bar can show, with the place it is in and whether it has anything to
    // say right now: the bar's status icons, the icons beside them and the tray's own apps
    // are one list here, because choosing where an icon goes is one decision whatever kind
    // of icon it is. The tray's apps come first: they are the ones that come and go.
    readonly property var rows: {
        const entries = GlobalConfig.bar.entries ?? [];
        const rows = [];
        for (const item of TrayRegistry.entries ?? []) {
            const id = TrayRegistry.rowOf(item.key);
            if (!item.running && Placement.rowOf(entries, id) === null)
                continue;
            rows.push({
                kind: "trayItem",
                id: id,
                key: item.key,
                place: root.placementOf(id),
                active: item.running !== false
            });
        }
        for (const widget of BarWidgets.allWidgets) {
            if (!BarWidgets.dragsItself(widget.id))
                continue;
            rows.push({
                kind: widget.id,
                id: widget.id,
                key: "",
                place: root.placementOf(widget.id),
                active: BarWidgets.saysSomething(widget.id)
            });
        }
        for (const icon of Config.bar.statusIcons.values ?? []) {
            const id = BarWidgets.statusIconPrefix + icon.id;
            rows.push({
                kind: "statusIcon",
                id: id,
                key: "",
                place: root.placementOf(id),
                active: BarWidgets.statusIconActive(icon.id)
            });
        }
        return rows;
    }

    readonly property var zones: {
        const zones = {};
        for (const widget of BarWidgets.allWidgets)
            zones[widget.id] = widget.zone;
        return zones;
    }

    readonly property var iconRows: {
        const trayItems = {};
        for (const item of TrayRegistry.entries ?? [])
            trayItems[item.key] = item;
        return (root.rows ?? []).map(row => {
            const tray = row.kind === "trayItem" ? trayItems[row.key] : null;
            const metaId = row.kind === "statusIcon" ? BarWidgets.statusIconId(row.id) : row.id;
            return Object.assign({}, row, {
                title: tray ? tray.title : BarIconMeta.nameOf(metaId),
                icon: tray ? tray.icon : BarIconMeta.iconOf(metaId),
                running: row.active,
                state: root.iconStateOf(row.id)
            });
        });
    }

    function kindOf(id: string): string {
        if (TrayRegistry.keyOfRow(id).length > 0)
            return "trayItem";
        const iconId = BarWidgets.statusIconId(id);
        if (iconId.length === 0)
            return "widget";
        return (Config.bar.statusIcons.values ?? []).some(icon => icon.id === iconId) ? "statusIcon" : "widget";
    }

    function declaredZone(id: string): string {
        return root.zones[id] ?? Placement.BAR_ZONE;
    }

    function anchorOf(id: string): string {
        switch (root.kindOf(id)) {
        case "statusIcon":
            return "statusIcons";
        case "trayItem":
            return "tray";
        default:
            return "";
        }
    }

    function placementOf(id: string): string {
        const row = Placement.rowOf(GlobalConfig.bar.entries ?? [], id);
        switch (root.kindOf(id)) {
        case "trayItem":
            return Placement.placeOf(row, Placement.trayFallback(TrayRegistry.stateOf(TrayRegistry.keyOfRow(id)), GlobalConfig.bar.tray.compact));
        case "statusIcon": {
            const iconId = BarWidgets.statusIconId(id);
            const icon = (Config.bar.statusIcons.values ?? []).find(icon => icon.id === iconId);
            return Placement.statusPlace(icon ? icon.enabled !== false : false, row, Placement.BAR);
        }
        default:
            return Placement.placeOf(row, Placement.BAR);
        }
    }

    // A switch asks for this: shown, or gone. Shown means drawn on the bar, because a
    // switch that puts an icon somewhere nobody can see it is not a switch anyone can
    // read: the box is where a drag puts things, not where a switch does.
    function setShown(id: string, shown: bool): void {
        if ((root.placementOf(id) !== Placement.OFF) === shown)
            return;
        root.setIconState(id, shown ? "visible" : "hidden");
    }

    function setTrayState(key: string, state: string): void {
        const id = TrayRegistry.rowFor(key);
        const row = Placement.rowOf(GlobalConfig.bar.entries ?? [], id);
        const options = state === "visible" && row && (row.zone ?? "") === Placement.TRAY_ZONE ? { zone: BarWidgets.trayCellZone() } : undefined;
        root.setPlacement(id, state === "hidden" ? Placement.OFF : state === "visible" ? Placement.BAR : Placement.TRAY, options);
    }

    function iconStateOf(id: string): string {
        const place = root.placementOf(id);
        return place === Placement.OFF ? "hidden" : place === Placement.TRAY ? "collapsed" : "visible";
    }

    function setIconState(id: string, state: string): void {
        if (root.kindOf(id) === "trayItem") {
            root.setTrayState(TrayRegistry.keyOfRow(id), state);
            return;
        }
        if (state === "hidden")
            root.setPlacement(id, Placement.OFF, undefined);
        else if (state === "collapsed")
            root.setPlacement(id, Placement.TRAY, undefined);
        else {
            const row = Placement.rowOf(GlobalConfig.bar.entries ?? [], id);
            const zone = row && (row.zone ?? "") !== Placement.TRAY_ZONE ? row.zone : root.declaredZone(id);
            const options = { zone: zone };
            if (row && row.inStatusPill !== undefined)
                options.inStatusPill = row.inStatusPill;
            root.setPlacement(id, Placement.BAR, options);
        }
    }

    function moveTray(from: int, to: int): void {
        TrayRegistry.move(from, to);
        root.orderTrayRows();
    }

    function moveTrayIcon(key: string, delta: int): void {
        TrayRegistry.moveBy(key, delta);
        root.orderTrayRows();
    }

    function orderTrayRows(): void {
        const entries = GlobalConfig.bar.entries ?? [];
        const ordered = Placement.arrangeTrayRows(entries, TrayRegistry.rowPrefix, GlobalConfig.bar.tray.order ?? []);
        root.replaceAll(ordered);
    }

    function forgetTrayIcon(key: string): void {
        const item = TrayRegistry.itemOf(key);
        const names = item ? TrayRegistry.keysOf(item) : [key];
        root.replaceAll((GlobalConfig.bar.entries ?? []).filter(entry => !names.includes(TrayRegistry.keyOfRow(entry.id ?? ""))));
        TrayRegistry.forget(key);
    }

    function resetTrayIcons(): void {
        root.replaceAll((GlobalConfig.bar.entries ?? []).filter(entry => TrayRegistry.keyOfRow(entry.id ?? "").length === 0));
        const tray = GlobalConfig.bar.tray;
        tray.resetOption("hiddenIcons");
        tray.resetOption("alwaysVisible");
        tray.resetOption("order");
    }

    function setPlacement(id: string, place: string, options: var): void {
        const kind = root.kindOf(id);
        const outcome = Placement.plan({
            rows: GlobalConfig.bar.entries ?? [],
            id: id,
            place: place,
            kind: kind,
            beforeId: options?.beforeId ?? "",
            zone: options?.zone,
            inStatusPill: options?.inStatusPill,
            declaredZone: root.declaredZone(id),
            widgets: BarWidgets.allWidgets,
            zones: root.zones,
            anchorOf: root.anchorOf,
            trayKey: kind === "trayItem" ? TrayRegistry.keyOfRow(id) : "",
            compact: GlobalConfig.bar.tray.compact
        });

        if (outcome.rows && !Placement.sameRows(outcome.rows, GlobalConfig.bar.entries ?? []))
            GlobalConfig.bar.entries = outcome.rows;

        if (outcome.iconEnabled !== undefined && outcome.iconEnabled !== null) {
            const values = Config.bar.statusIcons.values ?? [];
            const index = values.findIndex(icon => icon.id === BarWidgets.statusIconId(id));
            if (index >= 0 && values[index].enabled !== outcome.iconEnabled)
                GlobalConfig.bar.statusIcons.at(index).enabled = outcome.iconEnabled;
        }

        if (outcome.trayKey)
            TrayRegistry.setState(outcome.trayKey, outcome.trayState);

        if (options?.beforeKey && TrayRegistry.keyOfRow(id).length > 0)
            TrayRegistry.moveBefore(TrayRegistry.keyOfRow(id), options.beforeKey);
    }

    function replaceAll(entries: var): void {
        const next = (entries ?? []).slice();
        if (Placement.sameRows(next, GlobalConfig.bar.entries ?? []))
            return;
        GlobalConfig.bar.entries = next;
    }

    function resetToDefaults(): void {
        const node = GlobalConfig.bar;
        node.resetOption("entries");
        node.resetOption("statusIcons");
        node.tray.resetOption("alwaysVisible");
        node.tray.resetOption("hiddenIcons");
        node.tray.resetOption("order");
    }
}
