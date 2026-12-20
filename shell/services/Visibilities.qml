pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

Singleton {
    id: root

    property var screens: new Map()
    property var bars: new Map()
    property var docks: new Map()
    property var dockPanels: new Map()
    property var clipboardIcons: new Map()
    property var exclusions: new Map()
    property string initialSidebarTab: ""
    property string lastSidebarTab: "notifications"
    property int openDialogs: 0
    readonly property bool contextPopoutOpen: {
        for (const bar of bars.values())
            if (bar?.popouts?.isContextPopout || (bar?.popouts?.staysOpen && bar?.popouts?.hasCurrent))
                return true;
        return false;
    }
    readonly property bool sidebarPinned: GlobalConfig.sidebar.pinned
    // Live width while the pinned sidebar's edge is dragged; otherwise follows
    // sidebar.width, where 0 means the default width.
    property int sidebarWidth
    property bool sidebarResizing: false
    property string preOverviewActiveWindowAddress: ""
    property var overviewAppFilter: []
    property string dragAddress: ""
    property string dragOriginScreen: ""
    property real dragX: 0
    property real dragY: 0
    property real dragWidth: 0
    property real dragHeight: 0
    property string streamClaim: ""
    property DrawerVisibilities launcherScreen: null
    property string launcherMode: ""
    readonly property bool launcherOpen: launcherScreen !== null

    signal cycleOverview(bool backwards)
    signal exclusionBoundsChanged(ShellScreen screen)
    signal launcherOpened(string mode)

    function sidebarWidthFor(defaultWidth: real): real {
        return sidebarPinned && sidebarWidth > 0 ? sidebarWidth : defaultWidth;
    }

    function setSidebarWidth(width: int): void {
        // Also set the live width: the binding is off mid-drag, and a
        // double-click's second press starts one.
        sidebarWidth = Math.max(0, width);
        GlobalConfig.sidebar.width = sidebarWidth;
    }

    function sidebarOpenTab(): string {
        return GlobalConfig.sidebar.defaultTab === "last" ? lastSidebarTab : GlobalConfig.sidebar.defaultTab;
    }

    function load(screen: ShellScreen, visibilities: DrawerVisibilities): void {
        screens.set(Kwin.monitorFor(screen), visibilities);
        screens = new Map(screens);
        visibilities.launcherChanged.connect(() => { setLauncherOwner(visibilities, visibilities.launcher); });
        if (visibilities.launcher)
            setLauncherOwner(visibilities, true);
        visibilities.overviewChanged.connect(() => {
            if (visibilities.overview)
                Kwin.clearHighlight();
        });
        visibilities.sessionChanged.connect(() => {
            if (visibilities.session)
                Kwin.clearHighlight();
        });
    }

    function unload(visibilities: DrawerVisibilities): void {
        for (const monitor of screens.keys()) {
            if (screens.get(monitor) !== visibilities)
                continue;
            screens.delete(monitor);
            screens = new Map(screens);
            break;
        }
        if (launcherScreen === visibilities)
            clearLauncherOwner();
    }

    function registerBar(screen: ShellScreen, barWrapper: var): void {
        bars.set(screen.name, barWrapper);
        bars = new Map(bars);
    }
    function registerClipboardIcon(screenName: string, icon: var): void {
        if (!screenName)
            return;
        clipboardIcons.set(screenName, icon);
    }
    function unregisterClipboardIcon(screenName: string, icon: var): void {
        if (clipboardIcons.get(screenName) === icon)
            clipboardIcons.delete(screenName);
    }
    function registerDockPanel(screen: ShellScreen, dockPanelWrapper: var): void {
        dockPanels.set(screen.name, dockPanelWrapper);
        dockPanels = new Map(dockPanels);
    }
    function unregisterDockPanel(screen: ShellScreen): void {
        dockPanels.delete(screen.name);
        dockPanels = new Map(dockPanels);
    }
    function registerDock(screen: ShellScreen, dock: var): void {
        docks.set(screen.name, dock);
        docks = new Map(docks);
    }
    function unregisterDock(screen: ShellScreen): void {
        docks.delete(screen.name);
        docks = new Map(docks);
    }
    function registerExclusions(screen: ShellScreen, exclusionObj: var): void {
        exclusions.set(screen.name, exclusionObj);
        exclusions = new Map(exclusions);
        exclusionBoundsChanged(screen);
    }
    function exclusionsFor(screen: ShellScreen): var {
        return exclusions.get(screen?.name) ?? null;
    }
    function notifyExclusionBoundsChanged(screen: ShellScreen): void {
        exclusionBoundsChanged(screen);
    }
    function getForActive(): DrawerVisibilities {
        const monitor = Kwin.monitors.find(m => m.name === Kwin.cursorOutputName()) || Kwin.focusedMonitor;
        return screens.get(monitor) || screens.values().next().value;
    }
    function modeForText(text: string): string {
        const prefix = GlobalConfig.launcher.actionPrefix;
        if (!text.startsWith(prefix))
            return "";
        const rest = text.slice(prefix.length);
        const space = rest.indexOf(" ");
        return space < 0 ? "" : rest.slice(0, space);
    }
    function openLauncher(mode: string, outputName: string): void {
        // A disabled launcher has nothing to show: opening it anyway would leave
        // the drawers window grabbing input for a panel that is not there.
        if (!GlobalConfig.launcher.enabled)
            return;
        const output = outputName ? Kwin.monitors.find(monitor => monitor.name === outputName) : null;
        const v = (output ? screens.get(output) : launcherScreen) ?? getForActive();
        if (!v)
            return;
        launcherMode = mode;
        setLauncherOwner(v, true);
        launcherOpened(mode);
        v.launcher = true;
    }
    function activeBar(): var {
        const name = Kwin.cursorOutputName() || Kwin.focusedMonitor?.name || "";
        return bars.get(name) || bars.values().next().value || null;
    }
    function toggleClipboard(): void {
        const target = GlobalConfig.utilities.clipboardTarget ?? "bar";
        if (target === "launcher") {
            toggleLauncher("clipboard");
            return;
        }
        const bar = activeBar();
        const popouts = bar?.popouts;
        if (!popouts) {
            toggleLauncher("clipboard");
            return;
        }
        if (popouts.hasCurrent && popouts.currentName === "clipboard") {
            popouts.close();
            return;
        }
        popouts.sourcePanel = "bar";
        popouts.currentName = "clipboard";
        const icon = clipboardIcons.get(bar.screen.name);
        if (icon && icon.visible)
            popouts.currentCenter = bar.isHorizontal ? icon.mapToItem(null, icon.width / 2, 0).x : icon.mapToItem(null, 0, icon.height / 2).y;
        else
            popouts.currentCenter = (bar.isHorizontal ? bar.screen.width : bar.screen.height) / 2;
        popouts.staysOpen = true;
        popouts.hasCurrent = true;
    }
    function closeLauncher(): void {
        if (launcherScreen)
            launcherScreen.launcher = false;
    }
    function toggleLauncher(mode: string): void {
        if (launcherOpen && (mode === "" || launcherMode === mode)) {
            closeLauncher();
            return;
        }
        openLauncher(mode);
    }
    function drawerOpen(drawer: string): bool {
        if (drawer === "launcher")
            return launcherOpen;
        const v = getForActive();
        return v ? v[drawer] === true : false;
    }
    function setDrawer(drawer: string, open: bool): void {
        if (drawer === "launcher") {
            if (open)
                openLauncher("");
            else
                closeLauncher();
            return;
        }
        if (drawer === "overview") {
            setOverview(open);
            return;
        }
        const v = getForActive();
        if (v)
            v[drawer] = open;
    }

    function setLauncherOwner(visibilities: DrawerVisibilities, open: bool): void {
        if (!open) {
            if (launcherScreen !== visibilities)
                return;
            Kwin.clearHighlight();
            clearLauncherOwner();
            return;
        }
        // Closing the old drawer synchronously reports its launcher change.
        // Transfer ownership first so that callback cannot clear the new mode.
        launcherScreen = visibilities;
        for (const other of screens.values()) {
            if (other !== visibilities)
                other.launcher = false;
        }
    }
    function clearLauncherOwner(): void {
        launcherMode = "";
        launcherScreen = null;
    }
    function setDrag(address: string, x: real, y: real, w: real, h: real, originScreen: string): void {
        dragAddress = address;
        dragX = x;
        dragY = y;
        dragWidth = w;
        dragHeight = h;
        dragOriginScreen = originScreen;
    }

    function clearDrag(): void {
        dragAddress = "";
        dragOriginScreen = "";
    }

    function setOverview(visible: bool): void {
        if (!visible)
            overviewAppFilter = [];
        for (const visibilities of screens.values())
            visibilities.overview = visible;
    }

    function showAppWindows(names: var): void {
        overviewAppFilter = (names || []).filter(name => typeof name === "string" && name.length > 0);
        setOverview(true);
    }
    /// Only one transient surface at a time. The launcher, the drawers, the session dialog,
    /// the overview and the bar's panels all draw in the same part of the screen, so two of
    /// them open at once means one hides the other. Whichever opens last takes the screen;
    /// the callers name themselves in `except`. The sidebar, the notification stack, the OSD
    /// and the toasts are deliberately absent — they sit beside a surface, not over it.
    function closeTransients(except: string): void {
        for (const vis of screens.values()) {
            if (except !== "launcher")
                vis.launcher = false;
            if (except !== "dashboard")
                vis.dashboard = false;
            if (except !== "utilities")
                vis.utilities = false;
            if (except !== "session")
                vis.session = false;
        }
        if (except !== "overview")
            setOverview(false);
        if (except !== "popouts") {
            for (const bar of bars.values())
                bar?.popouts?.close();
        }
    }
    function closeContextPopouts(): void {
        for (const bar of bars.values())
            if (bar?.popouts?.isContextPopout || (bar?.popouts?.staysOpen && bar?.popouts?.hasCurrent))
                bar.popouts.close();
    }

    Binding on sidebarWidth {
        value: GlobalConfig.sidebar.width
        when: !sidebarResizing
        restoreMode: Binding.RestoreNone
    }

    Timer {
        id: pinRestore

        interval: 1500
        running: GlobalConfig.sidebar.pinned
        onTriggered: {
            const v = getForActive();
            if (v && GlobalConfig.sidebar.pinned)
                v.sidebar = true;
        }
    }

    IpcHandler {
        function showAppWindows(names: string): void {
            root.showAppWindows(names.split(","));
        }

        target: "overview"
    }
}
