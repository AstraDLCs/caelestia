pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils

Singleton {
    id: root

    readonly property var retiredStatusKeys: [
        { id: "lockStatus", key: "showLockStatus" },
        { id: "microphone", key: "showMicrophone" },
        { id: "kbLayout", key: "showKbLayout" },
        { id: "network", key: "showNetwork" },
        { id: "ethernet", key: "showNetwork" },
        { id: "bluetooth", key: "showBluetooth" },
        { id: "audio", key: "showAudio" },
        { id: "battery", key: "showBattery" },
        { id: "peripheralBattery", key: "showPeripheralBattery" },
        { id: "nightlight", key: "showNightLight" },
        { id: "notifications", key: "showNotifications" }
    ]
    readonly property var retiredIconNames: ({
            lockstatus: "lockStatus",
            kblayout: "kbLayout"
        })
    readonly property string orderFilePath: `${Paths.config}/status_icons_order.txt`

    function retiredOrder(order: string): var {
        const ids = [];
        for (const name of order.split(",")) {
            const id = root.retiredIconNames[name] ?? name;
            if (id && root.retiredStatusKeys.some(entry => entry.id === id) && !ids.includes(id))
                ids.push(id);
        }
        return ids;
    }

    function migrateStatusIcons(order: string): void {
        const status = GlobalConfig.bar.status;
        const icons = GlobalConfig.bar.statusIcons;

        if (icons.isOverride("values")) {
            if (order)
                Quickshell.execDetached(["rm", "-f", root.orderFilePath]);
            return;
        }

        if (!order && !root.retiredStatusKeys.some(entry => status.isOverride(entry.key)))
            return;

        const enabled = {};
        for (const entry of root.retiredStatusKeys)
            enabled[entry.id] = status[entry.key];

        const shipped = icons.values.map(entry => entry.id);
        const wanted = root.retiredOrder(order).filter(id => shipped.includes(id));
        for (const id of shipped)
            if (!wanted.includes(id))
                wanted.push(id);

        for (let i = 0; i < wanted.length; i++) {
            const from = icons.values.findIndex(entry => entry.id === wanted[i]);
            if (from >= 0 && from !== i)
                icons.move(from, i);
            icons.at(i).enabled = enabled[wanted[i]] ?? false;
        }

        for (const entry of root.retiredStatusKeys)
            status.resetOption(entry.key);
    }

    function migrateWorkspaceDisplay(): void {
        const workspaces = GlobalConfig.bar.workspaces;
        if (!workspaces.isOverride("useIcon"))
            return;

        workspaces.displayType = workspaces.useIcon ? BarWorkspaceDisplay.Shapes : BarWorkspaceDisplay.Text;
        workspaces.resetOption("useIcon");
    }

    function migrateDashboardMediaVisual(): void {
        const dashboard = GlobalConfig.dashboard;
        if (!dashboard.isOverride("useMediaShapes"))
            return;

        dashboard.mediaVisual = dashboard.useMediaShapes ? DashboardMediaVisual.Shapes : DashboardMediaVisual.Media;
        dashboard.resetOption("useMediaShapes");
    }

    function migrateQuickToggles(): void {
        const utilities = GlobalConfig.utilities;
        if (!utilities.isOverride("quickToggles"))
            return;

        const toggles = utilities.quickToggles || [];
        if (toggles.some(toggle => toggle.id === "gameMode"))
            return;

        const next = toggles.map(toggle => ({ id: toggle.id, enabled: toggle.enabled !== false }));
        const settings = next.findIndex(toggle => toggle.id === "settings");
        next.splice(settings < 0 ? next.length : settings + 1, 0, { id: "gameMode", enabled: true });
        utilities.quickToggles = next;
    }

    function migrateShellHealthQuickToggle(): void {
        const utilities = GlobalConfig.utilities;
        if (!utilities.isOverride("quickToggles"))
            return;

        const toggles = utilities.quickToggles || [];
        const existing = toggles.findIndex(toggle => toggle.id === "shellHealth");
        if (existing >= 0 && toggles[existing].enabled === false)
            return;

        const perPage = Math.max(2, Math.min(12, utilities.quickTogglesPerPage ?? 6));
        if (existing >= 0 && existing < perPage)
            return;

        const enabled = existing >= 0 ? toggles[existing].enabled !== false : true;
        const next = toggles.filter(toggle => toggle.id !== "shellHealth").map(toggle => ({
                    id: toggle.id,
                    enabled: toggle.enabled !== false
                }));
        let insertAt = next.findIndex(toggle => toggle.id === "settings");
        insertAt = insertAt < 0 ? 0 : insertAt + 1;
        if (insertAt >= perPage)
            insertAt = 0;
        next.splice(Math.min(insertAt, next.length), 0, { id: "shellHealth", enabled: enabled });
        utilities.quickToggles = next;
    }

    function migrateTemperatureUnits(): void {
        const services = GlobalConfig.services;

        if (services.isOverride("useFahrenheit")) {
            services.weatherUnits = services.useFahrenheit ? TemperatureUnit.Fahrenheit : TemperatureUnit.Celsius;
            services.resetOption("useFahrenheit");
        }

        if (services.isOverride("useFahrenheitPerformance")) {
            services.sensorUnits = services.useFahrenheitPerformance ? TemperatureUnit.Fahrenheit : TemperatureUnit.Celsius;
            services.resetOption("useFahrenheitPerformance");
        }
    }

    function migrateClockFormat(): void {
        const services = GlobalConfig.services;

        if (services.isOverride("useTwelveHourClock")) {
            services.clockFormat = services.useTwelveHourClock ? ClockFormat.TwelveHour : ClockFormat.TwentyFourHour;
            services.resetOption("useTwelveHourClock");
        }
    }

    function migratePerMonitor(): void {
        const workspaces = GlobalConfig.bar.workspaces;

        if (!workspaces.isOverride("perMonitorWorkspaces"))
            return;

        workspaces.perMonitor = workspaces.perMonitorWorkspaces;
        workspaces.resetOption("perMonitorWorkspaces");
    }

    function migrateDockPinned(): void {
        const dock = GlobalConfig.bar.dock;
        const launcher = GlobalConfig.launcher;
        if (!dock.isOverride("pinnedApps") && launcher.isOverride("favouriteApps")) {
            dock.pinnedApps = [...launcher.favouriteApps];
        }
    }

    function migrateTrayIcons(aliases: var): void {
        const tray = GlobalConfig.bar.tray;

        const rewrite = list => {
            const next = [...new Set(list.map(key => aliases[key] ?? key))];
            return next.length === list.length && next.every((key, i) => key === list[i]) ? null : next;
        };

        for (const name of ["alwaysVisible", "hiddenIcons", "order"]) {
            const next = rewrite(tray[name]);
            if (next)
                tray[name] = next;
        }

        for (const sub of tray.iconSubs.values)
            if (aliases[sub.id])
                sub.id = aliases[sub.id];
    }

    function migrateBrowserDefault(): void {
        const apps = GlobalConfig.general.apps;
        const browser = apps.browser;
        if (!apps.isOverride("browser") || browser.length !== 2 || browser[0] !== "xdg-open" || browser[1] !== "about:blank")
            return;

        apps.browser = ["xdg-open"];
    }

    function migrateLockFaceAuth(): void {
        const lock = GlobalConfig.lock;

        if (lock.isOverride("enableHowdy")) {
            lock.enableFaceAuth = lock.enableHowdy;
            lock.resetOption("enableHowdy");
        }
        if (lock.isOverride("maxHowdyTries")) {
            lock.maxFaceAuthTries = lock.maxHowdyTries;
            lock.resetOption("maxHowdyTries");
        }
        if (lock.isOverride("triggerHowdyOnWake")) {
            lock.triggerFaceAuthOnWake = lock.triggerHowdyOnWake;
            lock.resetOption("triggerHowdyOnWake");
        }
    }

    function migrateBarEntries(): void {
        const bar = GlobalConfig.bar;
        if (bar.statusIcons.isOverride("values") && !(bar.statusIcons.values ?? []).some(icon => icon.id === "clipboard"))
            bar.statusIcons.insert({ id: "clipboard", enabled: true });

        if (!bar.isOverride("entries"))
            return;

        const entries = bar.entries ?? [];
        let next = entries.slice();
        let changed = false;

        if (!entries.some(entry => entry.id === "tray")) {
            const after = ["updateIndicator", "github", "media", "clock", "statusIcons", "power"];
            let at = next.length;
            for (const id of after) {
                const found = next.findIndex(entry => entry.id === id);
                if (found >= 0) {
                    at = found;
                    break;
                }
            }
            next.splice(at, 0, { id: "tray", enabled: true, zone: "right" });
            changed = true;
        }

        if (!entries.some(entry => entry.id === "shellHealth")) {
            const updateAt = next.findIndex(entry => entry.id === "updateIndicator");
            next.splice(updateAt >= 0 ? updateAt + 1 : next.length, 0, { id: "shellHealth", enabled: false, zone: "right" });
            changed = true;
        }

        if (changed)
            bar.entries = next;
    }

    Component.onCompleted: {
        root.migrateWorkspaceDisplay();
        root.migrateDashboardMediaVisual();
        root.migrateQuickToggles();
        root.migrateShellHealthQuickToggle();
        root.migrateTemperatureUnits();
        root.migrateClockFormat();
        root.migratePerMonitor();
        root.migrateDockPinned();
        root.migrateBrowserDefault();
        root.migrateLockFaceAuth();
        root.migrateBarEntries();
        orderReader.running = true;
    }

    Process {
        id: orderReader

        command: ["cat", root.orderFilePath]

        stdout: StdioCollector {
            id: orderOutput
        }

        onExited: root.migrateStatusIcons(orderOutput.text.trim())
    }
}
