pragma Singleton

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Services
import qs.services
import "switcherModel.js" as SwitcherModel

Singleton {
    id: root

    property var catalogue: []
    property int nextOrdinal: 0

    // The launcher command still consumes the flat window list. The session owns
    // grouping, ordering and the selection independently of the visible layout.
    readonly property var items: root.project(root.currentContext("windows", false), "")
    readonly property var rows: root.session ? root.project(root.session, root.searchText) : root.items

    property var session: null
    readonly property bool isSwitching: session !== null
    property bool showing: false
    property bool searching: false
    property string searchText: ""
    property string selectedKey: ""
    property string keyBeforeSearch: ""
    property int lastIndex: 0
    readonly property int selectedIndex: rows.findIndex(row => row.key === selectedKey)
    readonly property var selected: rows[selectedIndex] ?? null

    // A D-Bus shortcut can arrive before the Wayland press or after the
    // release. Only an observed, unconsumed release identifies a quick tap.
    readonly property var recentReleases: new Map()

    // KWin acknowledges focus asynchronously. Keep the two ends of the
    // switch together even if another window briefly took focus in the grid.
    property var pendingSwitch: null

    function currentContext(scope: string, shortcut: bool): var {
        const request = root.pendingSwitch;
        const pending = shortcut && request && Kwin.pendingFocusAddress === request.to && Date.now() - request.at < 250
            ? Kwin.windowList.find(window => window.address === request.to) : null;
        const active = pending ?? (Kwin.activeWindow?.address ? Kwin.activeWindow : Kwin.lastActiveWindow);
        const output = pending?.output || Kwin.activeOutputName || Kwin.cursorOutputName();
        return {
            scope,
            previous: pending ? request.from : "",
            address: active?.address ?? "",
            appKey: SwitcherModel.appKey(active?.class),
            output,
            workspace: Kwin.activeWorkspaceUuidFor(output) || Kwin.activeWsId
        };
    }

    function project(context: var, queryText: string): var {
        const config = GlobalConfig.tabSwitch;
        let addresses = null;
        if (config.currentDesktopOnly && context.workspace) {
            // The helper handles pinned windows and accepts both UUIDs and indices.
            const _ = Kwin.windowList;
            addresses = new Set(Kwin.windowsForWorkspace(context.workspace, true).map(w => w.address));
        }
        // Use the requested pair for a rapid repeat without recording an
        // unconfirmed focus change in the real history.
        const windows = context.previous
            ? SwitcherModel.recentFirst(root.catalogue, context.address, context.previous) : root.catalogue;
        return SwitcherModel.project(windows, config, context, queryText, addresses);
    }

    function desktopName(client: var): string {
        const ws = Kwin.workspaces.find(w => w.id === client.workspace?.uuid || w.index === client.workspace?.id);
        return ws?.name || "";
    }

    function updateItems(): void {
        const previous = new Map(root.catalogue.map(window => [window.address, window]));
        const current = new Map();
        for (const client of Kwin.windowList) {
            if (!client.address || client.class?.toLowerCase().includes("xwaylandvideobridge"))
                continue;
            const old = previous.get(client.address);
            const app = client.class || "";
            current.set(client.address, {
                address: client.address,
                title: client.title || "",
                class: app,
                appKey: SwitcherModel.appKey(app),
                appName: (old?.class === app ? old.appName : DesktopEntries.heuristicLookup(app)?.name) || app,
                iconName: client.iconName || app,
                workspace: client.workspace?.id ?? "",
                workspaceUuid: client.workspace?.uuid ?? "",
                desktopName: root.desktopName(client),
                minimized: !!client.minimized,
                fullscreen: !!client.fullscreen,
                closeable: true,
                pid: client.pid || 0,
                monitor: client.output || "",
                wayland: true,
                firstSeen: old?.firstSeen ?? root.nextOrdinal++,
                size: [client.width || 0, client.height || 0],
                at: [client.x || 0, client.y || 0]
            });
        }

        const recent = root.catalogue.map(row => row.address).filter(address => current.has(address));
        const retained = new Set(recent);
        for (const address of current.keys()) {
            if (!retained.has(address))
                recent.push(address);
        }

        const active = Kwin.activeWindow?.address;
        const previousAddress = active && active === root.pendingSwitch?.to ? root.pendingSwitch.from : "";
        root.catalogue = SwitcherModel.recentFirst(recent.map(address => current.get(address)), active, previousAddress);
    }

    function reload(): void {
        root.updateItems();
    }

    function query(search: string): var {
        return root.project(root.currentContext("windows", false), search);
    }

    function labelFor(entry: var, compact: bool): string {
        const title = ((compact || entry.windowCount > 1) ? entry.appName : entry.title) || entry.appName || entry.title || qsTr("Untitled window");
        if (entry.windowCount > 1)
            return compact ? title : qsTr("%1 (%n windows)", "", entry.windowCount).arg(title);
        const caption = !compact && GlobalConfig.tabSwitch.showAppName && entry.appName && entry.appName !== title
            ? qsTr("%1 · %2").arg(entry.appName).arg(title) : title;
        return entry.minimized ? `(${caption})` : caption;
    }

    function targetOutput(context: var): string {
        const config = GlobalConfig.tabSwitch;
        switch (config.placement) {
        case "active":
            return context.output;
        case "named":
            if (Quickshell.screens.some(screen => screen.name === config.outputName))
                return config.outputName;
            break;
        }
        return Kwin.cursorOutputName() || context.output;
    }

    function select(key: string): void {
        const index = rows.findIndex(row => row.key === key);
        if (index < 0)
            return;
        lastIndex = index;
        selectedKey = key;
        refreshHighlight();
    }

    function cycle(delta: int): void {
        const index = SwitcherModel.indexAfter(rows, selectedIndex < 0 && delta < 0 ? 0 : selectedIndex, delta);
        if (index >= 0)
            select(rows[index].key);
    }

    function triggerCycleNext(): void { cycle(1); }
    function triggerCyclePrev(): void { cycle(-1); }

    function modifierPressed(modifier: string): bool {
        switch (modifier) {
        case "alt": return CUtils.isAltPressed();
        case "ctrl": return CUtils.isCtrlPressed();
        case "meta": return CUtils.isMetaPressed();
        case "shift": return CUtils.isShiftPressed();
        default: return false;
        }
    }

    function modifierChanged(modifier: string, pressed: bool): void {
        // This press belongs to the next chord. Finish the observed release
        // before the deferred callback can mistake it for a continuing hold.
        if (pressed && root.session?.releasedBeforeStart && root.session.hold.includes(modifier))
            root.accept(root.selectedKey);
        if (pressed || root.session?.hold.includes(modifier))
            root.recentReleases.delete(modifier);
        else
            root.recentReleases.set(modifier, Date.now());
    }

    function start(scope: string, direction: int, shortcut: string, fromLauncher: bool): void {
        if (!GlobalConfig.launcher.enabled)
            return;
        const resolvedScope = scope === "default" ? (GlobalConfig.tabSwitch.groupByApp ? "applications" : "windows") : scope;
        // A late shortcut can still be waiting for its deferred release when
        // the next chord arrives. Finish the tap before starting a new session.
        if (root.session?.releasedBeforeStart && !fromLauncher)
            root.accept(root.selectedKey);
        if (root.session && root.session.scope === resolvedScope && !fromLauncher) {
            root.cycle(direction);
            return;
        }
        root.updateItems();
        const context = root.currentContext(resolvedScope, !fromLauncher);
        const initial = root.project(context, "");
        if (!initial.length && !fromLauncher)
            return;
        root.cancel(false);
        context.order = new Map(initial.map((row, i) => [row.key, i]));
        context.hold = !fromLauncher && GlobalConfig.tabSwitch.activateOnRelease
            ? SwitcherModel.holdModifiers(shortcut, modifier => root.modifierPressed(modifier)) : [];
        context.target = root.targetOutput(context);
        context.fromLauncher = fromLauncher;
        root.session = context;
        root.searching = fromLauncher || (GlobalConfig.tabSwitch.searchEnabled && GlobalConfig.tabSwitch.searchOnOpen);
        const active = initial.findIndex(row => row.active);
        const index = !fromLauncher && GlobalConfig.tabSwitch.startOnSecond && active >= 0
            ? SwitcherModel.indexAfter(initial, active, direction)
            : (direction < 0 ? initial.length - 1 : 0);
        if (initial.length)
            root.select(initial[index].key);

        const now = Date.now();
        const tapped = context.hold.some(modifier => now - root.recentReleases.get(modifier) < 250);
        for (const modifier of context.hold)
            root.recentReleases.delete(modifier);
        if (tapped && !context.hold.some(modifier => root.modifierPressed(modifier))) {
            context.releasedBeforeStart = true;
            Qt.callLater(() => {
                if (root.session !== context)
                    return;
                context.releasedBeforeStart = false;
                root.release();
                if (root.session === context)
                    root.reveal();
            });
            return;
        }

        if (fromLauncher) {
            root.showing = true;
        } else if (GlobalConfig.tabSwitch.revealDelay > 0) {
            revealTimer.restart();
        } else {
            root.reveal();
        }
    }

    function reveal(): void {
        if (!root.session)
            return;
        root.showing = true;
        Visibilities.openLauncher("windows", root.session.target);
        root.refreshHighlight();
    }

    function enableSearch(): void {
        if (!root.session || !GlobalConfig.tabSwitch.searchEnabled)
            return;
        root.searching = true;
        // A search can outlive the invocation chord.
        if (root.session.hold.length)
            root.session = Object.assign({}, root.session, { hold: [] });
    }

    function setSearch(value: string): void {
        if (!root.session || root.searchText === value)
            return;
        if (value.length) {
            if (!root.searchText.length)
                root.keyBeforeSearch = root.selectedKey;
            root.enableSearch();
        }
        root.searchText = value;
        if (!value.length && root.keyBeforeSearch) {
            root.select(root.keyBeforeSearch);
            root.keyBeforeSearch = "";
        }
    }

    function accept(key: string): void {
        const entry = key ? rows.find(row => row.key === key) : root.selected;
        if (!entry || !root.catalogue.some(window => window.address === entry.address))
            return;
        const from = root.session?.address;
        root.cancel(true);
        root.pendingSwitch = from && from !== entry.address ? { from, to: entry.address, at: Date.now() } : null;
        Kwin.focusWindow(entry.address);
    }

    function release(): void {
        const hold = root.session?.hold ?? [];
        if (!hold.length)
            return;
        if (hold.some(modifier => root.modifierPressed(modifier)))
            return;

        if (root.selected)
            root.accept(root.selectedKey);
        else
            root.cancel(true);
    }

    function cancel(closeDrawer: bool): void {
        revealTimer.stop();
        // Close while the drawer still knows it is displaying the switcher.
        if (closeDrawer && root.showing)
            Visibilities.closeLauncher();
        root.showing = false;
        root.session = null;
        root.selectedKey = "";
        root.lastIndex = 0;
        root.keyBeforeSearch = "";
        root.searchText = "";
        root.searching = false;
        Kwin.clearHighlight();
    }

    function cancelIfSuperseded(): void {
        if (root.showing && (!Visibilities.launcherOpen || Visibilities.launcherMode !== "windows"))
            root.cancel(false);
    }

    function refreshHighlight(): void {
        if (root.showing && root.selected && GlobalConfig.tabSwitch.previewOnDesktop)
            Kwin.highlightWindow(root.selected.address);
        else
            Kwin.clearHighlight();
    }

    function perform(action: string, key: string): void {
        const row = key ? root.rows.find(entry => entry.key === key) : root.selected;
        const window = row ? root.catalogue.find(entry => entry.address === row.address) : null;
        if (!window || row.windowCount > 1)
            return;
        switch (action) {
        case "close":
            Kwin.closeWindow(window.address);
            break;
        case "minimize":
            if (window.minimized) {
                root.accept(row.key);
            } else {
                Kwin.minimizeWindow(window.address);
            }
            break;
        case "fullscreen":
            Kwin.setFullscreen(window.address, !window.fullscreen);
            break;
        }
    }

    function focusWindow(address: string): void {
        root.cancel(false);
        Kwin.focusWindow(address);
    }

    function closeWindow(address: string): void {
        Kwin.closeWindow(address);
    }

    onRowsChanged: {
        if (!root.session)
            return;
        const index = SwitcherModel.selectionAfter(rows, selectedKey, lastIndex);
        selectedKey = rows[index]?.key ?? "";
        lastIndex = Math.max(0, index);
        refreshHighlight();
    }

    Component.onCompleted: root.updateItems()

    Timer {
        id: revealTimer

        interval: Math.max(0, Math.min(750, GlobalConfig.tabSwitch.revealDelay))
        onTriggered: root.reveal()
    }

    Connections {
        function onWindowListChanged(): void { root.updateItems(); }
        function onActiveWindowChanged(): void {
            const active = Kwin.activeWindow?.address;
            root.updateItems();
            if (active && active !== root.pendingSwitch?.from)
                root.pendingSwitch = null;
        }
        function onWorkspacesChanged(): void { root.updateItems(); }

        target: Kwin
    }

    Connections {
        function onLauncherOpened(mode: string): void {
            if (root.session && mode !== "windows")
                root.cancel(false);
        }

        function onLauncherScreenChanged(): void { Qt.callLater(root.cancelIfSuperseded); }
        function onLauncherModeChanged(): void { Qt.callLater(root.cancelIfSuperseded); }

        target: Visibilities
    }

    Connections {
        function onEnabledChanged(): void {
            if (!GlobalConfig.tabSwitch.enabled && root.session)
                root.cancel(true);
        }

        function onPreviewOnDesktopChanged(): void { root.refreshHighlight(); }

        target: GlobalConfig.tabSwitch
    }
}
