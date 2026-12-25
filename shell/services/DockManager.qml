pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.services
import qs.utils
import "DockTiles.js" as DockTiles
import "DockState.js" as DockState
import "DockGeometry.js" as DockGeometry

Singleton {
    id: root

    property var _screens: ({})
    property bool _reorderActive: false
    property var _reorderSnapshot: null
    property var _launching: ({})
    property var _launchTimestamps: ({})
    property var _pinnedCache: ({})
    property var _entryCache: ({})
    property var _minimizeAnchors: ({})
    property var _geometries: ({})
    property var _preferredSource: ({})

    readonly property bool _useDockPanel: Boolean(Config.dockPanel && Config.dockPanel.enabled)

    readonly property string configuredDock: root._useDockPanel ? "dockPanel" : "bar"

    readonly property var _tileSettings: [
        GlobalConfig.bar.dock.pinnedApps,
        GlobalConfig.bar.dock.windowGrouping,
        GlobalConfig.bar.dock.currentDesktopOnly,
        GlobalConfig.bar.dock.allMonitors,
        GlobalConfig.bar.entries,
        GlobalConfig.dockPanel.enabled,
        GlobalConfig.dockPanel.pinnedApps,
        GlobalConfig.dockPanel.windowGrouping,
        GlobalConfig.dockPanel.currentDesktopOnly,
        GlobalConfig.dockPanel.allMonitors,
        GlobalConfig.dockPanel.syncPinnedApps
    ]

    readonly property bool _barDockShown: (GlobalConfig.bar.entries || []).some(e => e && e.id === "dock" && e.enabled !== false)

    readonly property bool reordering: _reorderActive
    readonly property var _screenNames: Screens.screens.map(s => s.name)

    signal minimizeGeometriesDirty(string screen, string source)

    function dockId(source: string): string {
        return source === "bar" || source === "dockPanel" ? source : root.configuredDock;
    }

    function _shown(source: string): bool {
        return root.dockId(source) === "dockPanel" ? root._useDockPanel : root._barDockShown;
    }

    function _key(screen: string, source: string): string {
        return `${root.dockId(source)}|${screen || ""}`;
    }

    function _configNodeFor(source: string): var {
        return root.dockId(source) === "dockPanel" ? GlobalConfig.dockPanel : GlobalConfig.bar.dock;
    }

    function _pinnedNodeFor(source: string): var {
        return GlobalConfig.dockPanel.syncPinnedApps ? GlobalConfig.dockPanel : root._configNodeFor(source);
    }

    function _pinnedAppsFor(source: string): var {
        return root._pinnedNodeFor(source).pinnedApps || [];
    }

    function _groupingFor(source: string): int {
        return root._configNodeFor(source).windowGrouping;
    }

    function _currentDesktopOnlyFor(source: string): bool {
        return root._configNodeFor(source).currentDesktopOnly;
    }

    function _allMonitorsFor(source: string): bool {
        return root._configNodeFor(source).allMonitors;
    }

    function dock(screen: string, source: string): var {
        const rec = _screens[root._key(screen, source)];

        return {
            model: rec ? rec.model : null,
            tiles: rec ? rec.tiles : [],
            count: rec ? rec.tiles.length : 0
        };
    }

    function tileFor(screen: string, id: string, source: string): var {
        const rec = _screens[root._key(screen, source)];
        if (!rec || !id)
            return null;

        for (let i = 0; i < rec.tiles.length; i++) {
            if (rec.tiles[i].id === id)
                return rec.tiles[i];
        }

        return null;
    }

    function _syncScreens(): void {
        const next = {};
        let changed = false;

        for (const screen of Screens.screens) {
            for (const source of ["bar", "dockPanel"]) {
                const key = `${source}|${screen.name || ""}`;
                const existing = _screens[key];
                if (existing) {
                    next[key] = existing;
                    continue;
                }

                next[key] = {
                    model: Qt.createQmlObject("import QtQuick; ListModel {}", root),
                    screen: screen.name || "",
                    source: source,
                    signature: "",
                    tiles: []
                };
                changed = true;
            }
        }

        if (!changed)
            changed = Object.keys(next).length !== Object.keys(_screens).length;

        _screens = next;
        if (changed)
            scheduleRebuild();
    }

    function scheduleRebuild(): void {
        Qt.callLater(root._rebuildAll);
    }

    // Both docks usually pin the same apps, so that list is resolved once per source
    // instead of once per record. Which windows a dock lists differs per dock, so each
    // record selects its own.
    function _rebuildAll(): void {
        if (_reorderActive)
            return;

        const pinned = {};

        for (const key of Object.keys(_screens)) {
            const rec = _screens[key];
            if (!root._shown(rec.source))
                continue;

            if (pinned[rec.source] === undefined)
                pinned[rec.source] = root._resolvePinned(root._pinnedAppsFor(rec.source));

            root._rebuild(rec, pinned[rec.source], root._toplevelsFor(rec.screen, rec.source));
        }

        root._pruneGeometries();
    }

    function _pruneGeometries(): void {
        const live = {};
        const wins = Kwin.windowList || [];
        for (let i = 0; i < wins.length; i++) {
            if (wins[i] && wins[i].address)
                live[String(wins[i].address)] = true;
        }
        for (const addr of Object.keys(root._preferredSource)) {
            if (!live[addr] || !root._shown(root._preferredSource[addr]))
                delete root._preferredSource[addr];
        }
        for (const key of Object.keys(root._geometries)) {
            const sep = key.indexOf("|");
            const src = sep >= 0 ? key.slice(0, sep) : "";
            const addr = sep >= 0 ? key.slice(sep + 1) : key;
            if (!live[addr] || !root._shown(src))
                delete root._geometries[key];
        }
    }

    function _rebuild(rec: var, pinned: var, toplevels: var): void {
        const built = DockTiles.build({
            toplevels: toplevels,
            pinned: pinned,
            grouping: _groupingMode(rec.source),
            previous: rec.tiles.map(t => t.id),
            activeAddress: Kwin.activeWindow && Kwin.activeWindow.address ? String(Kwin.activeWindow.address) : "",
            launching: _launching,
            matches: (appClass, tile) => Kwin.classNamesApp(appClass, [tile.id, tile.appClass]),
            resolve: (appClass, toplevel) => {
                const described = _resolveEntry(appClass);
                const entry = described.entry;
                if (!entry || WinIcons.isPlaceholderIcon(entry)) {
                    WinIcons.request(appClass, toplevel && toplevel.title ? toplevel.title : "", toplevel && toplevel.pid ? toplevel.pid : 0, toplevel && toplevel.address ? String(toplevel.address) : "");
                }
                return described;
            }
        });

        if (built.signature === rec.signature)
            return;

        rec.tiles = _syncModel(rec.model, built.tiles);
        rec.signature = built.signature;

        _launching = built.launching;
        _screens = Object.assign({}, _screens);
        root.minimizeGeometriesDirty(rec.screen, rec.source);
    }

    function _groupingMode(source: string): string {
        const grouping = root._groupingFor(source);
        if (grouping === DockWindowGrouping.Ungrouped)
            return "ungrouped";
        if (grouping === DockWindowGrouping.PinnedFirst)
            return "pinnedFirst";
        return "combined";
    }

    function _syncModel(model: var, tiles: var): var {
        let changed = tiles.length !== model.count;

        if (!changed) {
            for (let i = 0; i < tiles.length; i++) {
                if (tiles[i].id !== model.get(i).appId) {
                    changed = true;
                    break;
                }
            }
        }

        if (!changed)
            return tiles;

        for (let i = model.count - 1; i >= 0; i--) {
            if (!tiles.some(t => t.id === model.get(i).appId))
                model.remove(i);
        }

        for (const tile of tiles) {
            let exists = false;
            for (let i = 0; i < model.count; i++) {
                if (model.get(i).appId === tile.id) {
                    exists = true;
                    break;
                }
            }
            if (!exists)
                model.append({ appId: tile.id });
        }

        for (let i = 0; i < tiles.length; i++) {
            if (model.get(i).appId === tiles[i].id)
                continue;
            for (let j = i + 1; j < model.count; j++) {
                if (model.get(j).appId === tiles[i].id) {
                    model.move(j, i, 1);
                    break;
                }
            }
        }

        return tiles;
    }

    function _selectToplevels(list: var, screen: string, screenCount: int, allMonitors: bool, currentDesktopOnly: bool): var {
        const singleScreen = !screen || screenCount <= 1;

        const onScreen = allMonitors || singleScreen ? list : list.filter(w => {
            const out = w.output || w.monitor;
            return !out || out === screen;
        });

        if (!currentDesktopOnly)
            return onScreen;

        if (allMonitors && !singleScreen)
            return onScreen.filter(w => Kwin.isWindowOnWorkspace(w, Kwin.activeWorkspaceFor(w.output || w.monitor || screen), true));

        return Kwin.filterWindows(onScreen, Kwin.activeWorkspaceFor(screen || null), singleScreen ? "" : screen, true);
    }

    function _toplevelsFor(screen: string, source: string): var {
        return root._selectToplevels(Kwin.windowList || [], screen, Quickshell.screens.length, root._allMonitorsFor(source), root._currentDesktopOnlyFor(source));
    }

    function _resolvePinned(pinnedIds: var): var {
        const key = pinnedIds.join("\n");
        const cached = _pinnedCache[key];
        if (cached !== undefined)
            return cached;

        const entries = [];
        for (const pid of pinnedIds) {
            for (const entry of DesktopEntries.applications.values) {
                if (Strings.testRegex(pid, entry.id) && !entries.some(e => e.id === entry.id))
                    entries.push(entry);
            }
        }
        _pinnedCache[key] = entries;
        return entries;
    }

    function _resolveEntry(appClass: string): var {
        const cached = _entryCache[appClass];
        if (cached !== undefined)
            return cached;

        let entry = null;
        let iconName = appClass;
        if (appClass.toLowerCase().startsWith("steam_app_")) {
            const appId = appClass.substring(10);
            iconName = `steam_icon_${appId}`;
            entry = DesktopEntries.applications.values.find(e => e.id.toLowerCase() === `steam_app_${appId}.desktop` || e.id.toLowerCase() === `steam-${appId}.desktop`) || null;
        } else {
            entry = DesktopEntries.heuristicLookup(appClass) || null;
            if (!entry)
                entry = DesktopEntries.applications.values.find(e => Kwin.classNamesApp(appClass, [e.id])) || null;
            iconName = entry ? entry.id : (appClass.toLowerCase().split(/[^a-z0-9]/)[0] || appClass);
        }

        const resolved = { entry: entry, iconName: iconName };
        _entryCache[appClass] = resolved;
        return resolved;
    }

    function appDisplayName(appClass: string): string {
        const lower = (appClass || "").toLowerCase();
        if (lower === "org.quickshell" || lower === "quickshell")
            return qsTr("Nexus");
        const entry = _resolveEntry(appClass).entry;
        if (entry?.name)
            return entry.name;
        if (appClass) {
            const base = appClass.split('.').pop() || appClass;
            return base.charAt(0).toUpperCase() + base.slice(1);
        }
        return "";
    }

    function appIconSource(appClass: string, window: var): string {
        const entry = _resolveEntry(appClass).entry;
        if (entry) {
            const src = WinIcons.sourceFor(entry, appClass, window?.iconName ?? "", window?.pid ?? 0);
            if (src)
                return src;
        }
        if (window) {
            const src = WinIcons.sourceForClient(window);
            if (src)
                return src;
        }
        return Icons.getAppIcon(appClass, "application-x-executable");
    }

    function appDescriptor(appClass: string, window: var): var {
        const entry = _resolveEntry(appClass).entry;
        return {
            key: (entry?.id || appClass || "").toLowerCase(),
            name: root.appDisplayName(appClass) || appClass,
            iconSource: root.appIconSource(appClass, window),
            entry: entry
        };
    }

    function registerMinimizeAnchor(screen: string, source: string, item: var): void {
        const src = root.dockId(source);
        const key = `${screen || ""}|${src}`;
        if (item) {
            root._minimizeAnchors[key] = item;
            root.minimizeGeometriesDirty(screen || "", src);
        } else {
            delete root._minimizeAnchors[key];
        }
    }

    function activate(tile: var, source: string): void {
        if (!tile)
            return;

        const src = root.dockId(source || "");

        if (tile.toplevels && tile.toplevels.length > 0) {
            let activeIdx = -1;
            const activeAddr = Kwin.activeWindow && Kwin.activeWindow.address ? String(Kwin.activeWindow.address) : "";

            for (let i = 0; i < tile.toplevels.length; i++) {
                const top = tile.toplevels[i];
                if (!top.minimized && (top.focused || (activeAddr !== "" && activeAddr === String(top.address)))) {
                    activeIdx = i;
                    break;
                }
            }

            if (tile.toplevels.length === 1) {
                const addr = String(tile.toplevels[0].address);
                root._useMinimizeSource(addr, src);
                if (activeIdx === 0)
                    Kwin.minimizeWindow(addr);
                else
                    Kwin.focusWindow(addr);
            } else {
                const nextIdx = activeIdx !== -1 ? (activeIdx + 1) % tile.toplevels.length : 0;
                const addr = String(tile.toplevels[nextIdx].address);
                root._useMinimizeSource(addr, src);
                Kwin.focusWindow(addr);
            }
        } else if (tile.entry) {
            _trackLaunch(tile.appClass || tile.id);
            Launch.launchEntry(tile.entry);
        }
    }

    function _useMinimizeSource(address: string, source: string): void {
        if (!address)
            return;
        const src = root.dockId(source);
        const other = src === "dockPanel" ? "bar" : "dockPanel";
        const otherGeom = root._geometries[`${other}|${address}`];
        if (otherGeom)
            MinimizeGeometry.clearGeometry(otherGeom.sourceItem, address);
        root._preferredSource[address] = src;
        const geom = root._geometries[`${src}|${address}`];
        console.debug("[DockManager] minimize target", address, "->", src, geom ? `${geom.x},${geom.y} ${geom.w}x${geom.h}` : "no-geom");
        if (geom)
            MinimizeGeometry.setGeometry(geom.sourceItem, address, geom.x, geom.y, geom.w, geom.h);
    }

    function _trackLaunch(key: string): void {
        if (!key)
            return;

        const next = DockState.trackLaunch(_launching, _launchTimestamps, key, Date.now());
        _launchTimestamps = next.timestamps;
        _launching = next.launching;
        scheduleRebuild();
    }

    function _activeScreen(): string {
        const names = _screenNames;
        const focused = Kwin.focusedMonitor;
        return DockState.activeScreen(names, Kwin.cursorOutputName(), focused && focused.name ? focused.name : "", names.length > 0 ? names[0] : "");
    }

    function activateIndex(idx: int): void {
        const rec = _screens[root._key(root._activeScreen(), root.configuredDock)];
        const tile = DockState.tileAtIndex(rec ? rec.tiles : null, idx);
        if (tile)
            activate(tile);
    }

    function activateNewIndex(idx: int): void {
        const rec = _screens[root._key(root._activeScreen(), root.configuredDock)];
        const tile = DockState.tileAtIndex(rec ? rec.tiles : null, idx);
        if (!tile)
            return;

        if (tile.entry) {
            _trackLaunch(tile.appClass || tile.id);
            Launch.launchEntry(tile.entry);
        } else if (tile.toplevels && tile.toplevels.length > 0) {
            activate(tile);
        }
    }

    function moveTile(screen: string, from: int, to: int, source: string): void {
        const rec = _screens[root._key(screen, source)];

        if (!rec) return;
        const tiles = DockState.reorderMove(rec.tiles, from, to);
        if (!tiles) return;

        rec.tiles = _syncModel(rec.model, tiles);
        _screens = Object.assign({}, _screens);
    }

    function beginReorder(screen: string, source: string): void {
        _reorderActive = true;

        const rec = _screens[root._key(screen, source)];
        _reorderSnapshot = DockState.reorderSnapshot(rec ? rec.tiles : null);
    }

    function endReorder(screen: string, source: string): void {
        _reorderActive = false;
        _reorderSnapshot = null;
        _saveOrder(screen, source);
    }

    function cancelReorder(screen: string, source: string): void {
        _reorderActive = false;

        const rec = _screens[root._key(screen, source)];
        if (rec && _reorderSnapshot) {
            rec.tiles = _syncModel(rec.model, _reorderSnapshot);
            _screens = Object.assign({}, _screens);
        }

        _reorderSnapshot = null;
    }

    function _saveOrder(screen: string, source: string): void {
        const rec = _screens[root._key(screen, source)];
        if (!rec)
            return;

        const pinned = DockState.pinnedIds(rec.tiles);
        const current = root._pinnedAppsFor(source);

        if (DockState.orderChanged(current, pinned))
            root._pinnedNodeFor(source).pinnedApps = pinned;

        rec.signature = "";
    }

    function desktopEntry(appClass: string): var {
        return _resolveEntry(appClass).entry;
    }

    function pinnedByPattern(id: string, source: string): bool {
        return Strings.testRegexPatterns(root._pinnedAppsFor(source), id);
    }

    function _matchesApp(pattern: string, id: string): bool {
        return DockState.matchesApp(pattern, id, (p, value) => Strings.testRegex(p, value));
    }

    function isPinned(id: string, source: string): bool {
        return DockState.isPinned(root._pinnedAppsFor(source), id, (p, value) => root._matchesApp(p, value));
    }

    function pinApp(id: string, source: string): void {
        const targetNode = root._pinnedNodeFor(source);
        targetNode.pinnedApps = DockState.pin(targetNode.pinnedApps, id, (p, value) => root._matchesApp(p, value));
    }

    function unpinApp(id: string, source: string): void {
        const targetNode = root._pinnedNodeFor(source);
        targetNode.pinnedApps = DockState.unpin(targetNode.pinnedApps, id, (p, value) => root._matchesApp(p, value));
    }

    function publishMinimizeGeometries(screen: string, sourceItem: var, win: var, isHorizontal: bool, originX: real, originY: real, itemSize: real, spacing: real, span: real, scrolled: real, position: string, source: string): void {
        if (!win || span <= 0 || itemSize <= 0)
            return;

        const rec = _screens[root._key(screen, source)];
        if (!rec) return;

        const src = root.dockId(source);
        const rawAnchor = root._minimizeAnchors[`${screen || ""}|${src}`] ?? null;
        const edgeAnchor = rawAnchor && rawAnchor.visible ? rawAnchor : null;
        const targetItem = edgeAnchor || sourceItem;

        for (let i = 0; i < rec.tiles.length; i++) {
            const tops = rec.tiles[i].toplevels || [];
            if (tops.length === 0)
                continue;

            const rect = DockGeometry.minimizeRect({
                index: i,
                itemSize: itemSize,
                spacing: spacing,
                scrolled: scrolled,
                span: span,
                isHorizontal: isHorizontal,
                originX: originX,
                originY: originY,
                position: position,
                edgeAnchor: Boolean(edgeAnchor),
                winWidth: win ? win.width : 0,
                winHeight: win ? win.height : 0
            });
            const x = rect.x;
            const y = rect.y;
            const w = rect.w;
            const h = rect.h;

            for (let j = 0; j < tops.length; j++) {
                const address = tops[j] && tops[j].address;
                if (address) {
                    const addr = String(address);
                    root._geometries[`${src}|${addr}`] = { sourceItem: targetItem, x: x, y: y, w: w, h: h };
                    const preferred = root._preferredSource[addr];
                    const activePreferred = preferred && root._shown(preferred) ? preferred : "";
                    if (!activePreferred ? (src === root.configuredDock || !root._shown(root.configuredDock) || !root._geometries[`${root.configuredDock}|${addr}`]) : activePreferred === src)
                        MinimizeGeometry.setGeometry(targetItem, addr, x, y, w, h);
                }
            }
        }
    }

    on_ScreenNamesChanged: root._syncScreens()
    on_UseDockPanelChanged: root.minimizeGeometriesDirty("", "")
    on_BarDockShownChanged: root.minimizeGeometriesDirty("", "")

    on_TileSettingsChanged: {
        root._pinnedCache = ({});
        root.scheduleRebuild();
    }

    Component.onCompleted: {
        root._syncScreens();
        root.scheduleRebuild();
    }

    Timer {
        id: staleLaunchTimer

        interval: 2000
        repeat: true
        running: Object.keys(root._launching).length > 0
        onTriggered: {
            const next = DockState.expireLaunching(root._launching, root._launchTimestamps, Date.now(), 15000);
            if (next.changed) {
                root._launchTimestamps = next.timestamps;
                root._launching = next.launching;
                root.scheduleRebuild();
            }
        }
    }

    Connections {
        function onWindowListChanged(): void {
            root.scheduleRebuild();
        }

        function onActiveWindowChanged(): void {
            root.scheduleRebuild();
        }

        function onActiveWsIdChanged(): void {
            if (root._currentDesktopOnlyFor("bar") || root._currentDesktopOnlyFor("dockPanel"))
                root.scheduleRebuild();
        }

        function onActiveByOutputChanged(): void {
            if (root._currentDesktopOnlyFor("bar") || root._currentDesktopOnlyFor("dockPanel"))
                root.scheduleRebuild();
        }

        target: Kwin
    }

    Connections {
        function onValuesChanged(): void {
            root._pinnedCache = ({});
            root._entryCache = ({});
            for (const key of Object.keys(root._screens))
                root._screens[key].signature = "";
            root.scheduleRebuild();
        }

        target: DesktopEntries.applications
    }
}
