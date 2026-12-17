import QtQuick
import QtTest
import qs.components.images
import qs.modules.background as Background
import qs.modules.overview as Overview
import qs.modules.drawers as Drawers
import Quickshell
import Quickshell.Io
import qs.services
import qs.components
import qs.components.images as Images
import qs.modules.launcher as LauncherViews
import qs.modules.launcher.items as LauncherItems
import qs.modules.launcher.services as Launcher
import Caelestia
import Caelestia.Config

ShellRoot {
    id: root

    readonly property string fullscreenOutputs: Quickshell.screens
        .filter(screen => Kwin.hasFullscreenOn(screen.name)).map(screen => screen.name).sort().join(",") || "none"
    readonly property double loadedAt: Date.now()
    // Remember whether a window existed even if Qt deletes it and clears the reference.
    property bool hadDrawerWindow: false
    property QtObject previousDrawerWindow

    Window { title: "Fullscreen test game"; visibility: Window.FullScreen }
    Window { title: "Fullscreen test app"; visible: true; width: 320; height: 240 }

    Drawers.ContentWindow {
        id: drawer
        screen: Quickshell.screens[0]
        property bool cutOffToast: false
        onVisibleChanged: {
            if (!visible && Toaster.toasts.some(t => t.title === "Fullscreen toast" && t.closed))
                cutOffToast = true;
        }
    }
    LazyLoader { id: backgrounds; Background.Background {} }
    TestCase { id: input; when: false }
    DrawerVisibilities { id: other }

    function findItem(item: Item, matches: var): var {
        if (matches(item))
            return item;
        for (const child of item.children) {
            const match = findItem(child, matches);
            if (match)
                return match;
        }
        return null;
    }

    IpcHandler {
        target: "test"
        function ready(): bool {
            return Kwin.windowList.filter(w => w.title.startsWith("Fullscreen test ")).length === 2;
        }
        function openLauncher(): void { drawer.visibilities.launcher = true; }
        function closeLauncher(): void { drawer.visibilities.launcher = false; }
        function loadDesktop(): void { backgrounds.active = true; }
        function gameEnabled(): bool { return GameMode.enabled; }
        function helperActive(): bool { return GameMode._wantAuto; }
        function effectsIdle(): bool { return !GameMode.applyingEffects; }
        function gameSurfaces(): string {
            const desktop = backgrounds.item?.instances.find(win => win.screen === drawer.screen);
            if (!desktop)
                return "missing";
            return [GameMode.enabled, !!drawer.contentItem.Window.window, !!desktop.contentItem.Window.window].join(",");
        }
        function showToast(): void {
            GlobalConfig.utilities.toasts.fullscreen = "important";
            Toaster.toast("Fullscreen toast", "", "", Toast.Warning);
        }
        function closeToast(): void { Toaster.toasts.find(t => t.title === "Fullscreen toast").close(); }
        function cutOffToast(): bool { return drawer.cutOffToast; }
        function osd(open: bool): void {
            GlobalConfig.osd.showInFullscreen = true;
            drawer.visibilities.osd = open;
        }
        function setOverview(open: bool): void { Visibilities.setOverview(open); }
        function hasOverviewPreview(): bool {
            // The workspace strip also uses WindowPreview for its icons.
            const grid = root.findItem(drawer.contentItem, item => item instanceof Overview.WindowGrid);
            return grid?.cardItems.some(card => root.findItem(card, item => item instanceof WindowPreview)) ?? false;
        }
        function launcherReady(): bool {
            return drawer.visibilities.launcher && drawer.bar.shouldBeVisible && drawer.contentItem.Window.active;
        }
        function crossDock(): bool {
            const dockItem = root.findItem(drawer.bar, item => item.tile?.isPinned === true && item.visible);
            if (!dockItem)
                return false;
            input.mouseMove(drawer.contentItem, drawer.width / 2, drawer.height / 2);
            input.mouseMove(dockItem, dockItem.width / 2, dockItem.height / 2);
            return true;
        }
        function clickAudio(): bool {
            const audio = root.findItem(drawer.bar, item => item.iconId === "audio" && item.visible);
            if (!audio)
                return false;
            input.mouseClick(audio, audio.width / 2, audio.height / 2, Qt.LeftButton);
            return true;
        }
        function audioOpen(): bool {
            // Wait for both sides of the focus handoff before refocusing the game.
            return !drawer.visibilities.launcher && drawer.bar.popouts.hasCurrent
                && drawer.bar.popouts.currentName === "audio" && !drawer.hasFullscreen
                && drawer.contentItem.Window.active && !Kwin.activeWindow?.fullscreen;
        }
        function dockPreview(): bool {
            return drawer.bar.popouts.hasCurrent && drawer.bar.popouts.currentName === "dockhover";
        }
        function suppressed(): bool { return drawer.hasFullscreen && !drawer.bar.popouts.hasCurrent; }
        function barOpen(): bool {
            return drawer.bar.shouldBeVisible && drawer.bar.height >= drawer.bar.contentWidth && drawer.fsTransitionProg === 0;
        }
        function outputs(): string { return root.fullscreenOutputs; }
        function loadedAt(): string { return String(root.loadedAt); }
        function outsideOpen(): bool { return Kwin.windowList.some(w => w.title === "Outside game"); }
        function switchScreens(): bool {
            const second = Quickshell.screens[1];
            Visibilities.load(second, other);
            Visibilities.openLauncher("", drawer.screen.name);
            const openedHere = drawer.visibilities.launcher;
            Visibilities.openLauncher("windows", second.name);
            const moved = other.launcher && !drawer.visibilities.launcher && Visibilities.launcherMode === "windows";
            Visibilities.closeLauncher();
            Visibilities.unload(other);
            return openedHere && moved;
        }
        function quickTap(delay: int): bool {
            GlobalConfig.tabSwitch.revealDelay = delay;
            Launcher.Windows.modifierChanged("alt", false);
            Launcher.Windows.start("windows", 1, "Alt+Tab", false);
            return Launcher.Windows.isSwitching && !Visibilities.launcherOpen;
        }
        function beforePress(): void {
            GlobalConfig.tabSwitch.revealDelay = 0;
            Launcher.Windows.start("windows", 1, "Alt+Tab", false);
        }
        function switcherVisible(): bool { return Launcher.Windows.isSwitching && Visibilities.launcherOpen; }
        function fullscreenSettled(): bool {
            return drawer.hasFullscreen && drawer.fsTransitionProg === 1
                && !!drawer.contentItem.Window.window !== GameMode.enabled;
        }
        function openFullscreenGrid(): bool {
            root.previousDrawerWindow = drawer.contentItem.Window.window;
            root.hadDrawerWindow = !!root.previousDrawerWindow;
            beforePress();
            const launcher = root.findItem(drawer.contentItem, item => item instanceof LauncherViews.Wrapper);
            return switcherVisible() && launcher?.opacity === 1;
        }
        function gridFocused(): bool {
            const grid = root.findItem(drawer.contentItem, item => item instanceof LauncherViews.WindowSwitcherGrid);
            return switcherVisible() && drawer.contentItem.Window.active && !!grid?.currentItem?.visible
                && (!root.hadDrawerWindow || root.previousDrawerWindow === drawer.contentItem.Window.window);
        }
        function releaseSwitcher(): void { Launcher.Windows.release(); }
        function gameActive(): bool {
            return !drawer.contentItem.Window.active && Kwin.activeWindow?.title === "Fullscreen test game";
        }
        function appActive(): bool { return Kwin.activeWindow?.title === "Fullscreen test app"; }
        function activeTitle(): string { return Kwin.activeWindow?.title ?? ""; }
        function selectedTitle(): string { return Launcher.Windows.selected?.title ?? ""; }
        function pressTab(): void {
            GlobalConfig.tabSwitch.revealDelay = 750;
            Launcher.Windows.start("default", 1, "Alt+Tab", false);
        }
        function releaseAlt(): void {
            Launcher.Windows.modifierChanged("alt", false);
            Launcher.Windows.release();
        }
        function focusSettled(): bool { return !Kwin.pendingFocusAddress; }
        function rePressAlt(): bool {
            Launcher.Windows.modifierChanged("alt", false);
            pressTab();
            const pending = Launcher.Windows.isSwitching;
            Launcher.Windows.modifierChanged("alt", true);
            return pending && !Launcher.Windows.isSwitching;
        }
        function twoTaps(late: bool): string {
            // Deliver both shortcuts before KWin can confirm the first activation.
            if (late)
                Launcher.Windows.modifierChanged("alt", false);
            pressTab();
            const first = selectedTitle();
            if (!late) {
                releaseAlt();
                Launcher.Windows.modifierChanged("alt", true);
            }
            // In the late case both shortcuts beat the second modifier update.
            pressTab();
            const second = selectedTitle();
            releaseAlt();
            return first + "," + second;
        }
        function scaleSwitcher(): void {
            GlobalConfig.appearance.font.followSystemScale = false;
            GlobalConfig.appearance.font.scale = 2;
            GlobalConfig.tabSwitch.previewScale = 50;
            GlobalConfig.tabSwitch.controlsVisibility = "selected";
        }
        function switcherFits(): bool {
            const grid = GlobalConfig.tabSwitch.layout === TabSwitchLayout.Grid;
            const view = root.findItem(drawer.contentItem, item => grid
                ? item instanceof LauncherViews.WindowSwitcherGrid : item instanceof LauncherViews.WindowSwitcherList);
            const card = view?.currentItem;
            if (!card || card.scale !== 1 || view.moving || view.currentIndex !== Launcher.Windows.selectedIndex
                    || view.count !== Launcher.Windows.rows.length || card.modelData.key !== Launcher.Windows.selectedKey)
                return false;
            const label = root.findItem(card, item => item.text?.startsWith?.("Fullscreen test "));
            const actions = root.findItem(card, item => item instanceof LauncherItems.WindowSwitcherActions);
            if (!label?.visible || !actions?.visible)
                return false;
            const top = actions.mapToItem(card, 0, 0);
            const bottom = label.mapToItem(view, 0, label.height);
            if (grid) {
                const preview = root.findItem(card, item => item instanceof Images.WindowPreview);
                if (!preview || preview.width <= 0 || preview.height <= 0)
                    return false;
                const corner = preview.mapToItem(card, preview.width, preview.height);
                if (corner.y > label.mapToItem(card, 0, 0).y || (corner.x > top.x && preview.y < top.y + actions.height))
                    return false;
            }
            return top.x >= 0 && top.x + actions.width <= card.width && bottom.y <= view.height
                && top.y + actions.height <= label.mapToItem(card, 0, 0).y;
        }
        function filterSwitcher(): void {
            Launcher.Windows.select(Launcher.Windows.rows[1].key);
            Launcher.Windows.setSearch("Fullscreen test game");
        }
        function clearFilter(): void { Launcher.Windows.setSearch(""); }
        function gridLayout(): void {
            GlobalConfig.tabSwitch.livePreviews = false;
            GlobalConfig.tabSwitch.layout = TabSwitchLayout.Grid;
        }
        function resetSwitcher(): void {
            GlobalConfig.appearance.font.scale = 1;
            GlobalConfig.appearance.font.followSystemScale = true;
            GlobalConfig.tabSwitch.layout = TabSwitchLayout.Caelestia;
            GlobalConfig.tabSwitch.livePreviews = true;
            GlobalConfig.tabSwitch.previewScale = 100;
            GlobalConfig.tabSwitch.controlsVisibility = "hover";
        }
        function cancelSwitcher(): void { Launcher.Windows.cancel(true); }
        function switcherClosed(): bool { return !Launcher.Windows.isSwitching && !Visibilities.launcherOpen; }
    }
}
