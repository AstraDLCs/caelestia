pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services
import qs.utils

/// The visual presets: one decision that sets every effect the shell and the
/// desktop compositor draw, and a way back to whatever was there before.
///
/// Applying a preset captures the values it is about to replace the first time,
/// so switching between presets keeps the original setup instead of chaining
/// each preset onto the last. That capture, and the preset that is active, live
/// in a small JSON file so a shell restart does not lose the way back.
///
/// The compositor half is separate: KDE keeps the previous blur and animation
/// values in its own file, exactly as Game Mode does, and Hyprland changes are
/// runtime keywords that a reload of the user's config discards. Game Mode owns
/// the same switches, so a preset cannot be applied while it is on.
Singleton {
    id: root

    readonly property bool onHyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property string snapshotPath: `${Paths.state}/performance-presets.json`
    readonly property string kwinStatePath: `${Paths.state}/performance-presets-kwin`

    /// True while the compositor effects are controlled by Game Mode, where a
    /// preset would fight it for the same switches.
    readonly property bool blocked: GameMode.enabled

    property string activePreset: ""
    property bool hasSnapshot: false
    property var snapshot: ({})

    readonly property string systemScript: `
p="$1"; mode="$2"; visuals="$3"
if [ "$mode" = "restore" ]; then
    blur="$(sed -n 1p "$p" 2>/dev/null)"
    anim="$(sed -n 2p "$p" 2>/dev/null)"
    [ -n "$blur" ] || blur=true
    [ -n "$anim" ] || anim=1
    rm -f "$p"
else
    if [ ! -e "$p" ]; then
        mkdir -p "$(dirname "$p")"
        printf "%s\\n%s\\n" \
            "$(kreadconfig6 --file kwinrc --group Plugins --key blurEnabled --default true)" \
            "$(kreadconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --default 1)" > "$p"
    fi
    if [ "$visuals" = "1" ]; then blur=true; anim=1; else blur=false; anim=0; fi
fi
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled "$blur"
kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify "$anim"
qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
`

    /// The settings a preset owns. Booleans are the switches the rest of the
    /// shell reads; the two qreal values only matter while transparency is on.
    readonly property var settings: [
        {
            id: "transparency",
            get: () => Config.appearance.transparency.enabled,
            set: v => GlobalConfig.appearance.transparency.enabled = v
        },
        {
            id: "transparencyBase",
            get: () => Config.appearance.transparency.base,
            set: v => GlobalConfig.appearance.transparency.base = v
        },
        {
            id: "blur",
            get: () => Config.appearance.blur,
            set: v => GlobalConfig.appearance.blur = v
        },
        {
            id: "blurMask",
            get: () => Config.appearance.blurMask,
            set: v => GlobalConfig.appearance.blurMask = v
        },
        {
            id: "animations",
            get: () => Config.appearance.anim.enabled,
            set: v => GlobalConfig.appearance.anim.enabled = v
        },
        {
            id: "visualiser",
            get: () => Config.background.visualiser.enabled,
            set: v => GlobalConfig.background.visualiser.enabled = v
        },
        {
            id: "snowfall",
            get: () => Config.background.musicSnowfall.enabled,
            set: v => GlobalConfig.background.musicSnowfall.enabled = v
        },
        {
            id: "overviewBlur",
            get: () => Config.overview.enableOverviewBlur,
            set: v => GlobalConfig.overview.enableOverviewBlur = v
        },
        {
            id: "overviewWallpaperBlur",
            get: () => !Config.overview.disableWallpaperBlur,
            set: v => GlobalConfig.overview.disableWallpaperBlur = !v
        },
        {
            id: "lockBlur",
            get: () => Config.lock.blurWallpaper,
            set: v => GlobalConfig.lock.blurWallpaper = v
        },
        {
            id: "dockMagnification",
            get: () => Config.dockPanel.magnification,
            set: v => GlobalConfig.dockPanel.magnification = v
        },
        {
            id: "panelTransparency",
            get: () => Config.utilities.toasts.transparency,
            set: v => GlobalConfig.utilities.toasts.transparency = v
        },
        {
            id: "ambientColor",
            get: () => Config.dashboard.ambientColor,
            set: v => GlobalConfig.dashboard.ambientColor = v
        },
        {
            id: "onlyRunWidgetsWhenVisible",
            get: () => Config.background.onlyRunWidgetsWhenVisible,
            set: v => GlobalConfig.background.onlyRunWidgetsWhenVisible = v
        }
    ]

    /// The two fixed presets. `system` decides whether the compositor keeps
    /// its blur and animations; the shell values are the effects it draws.
    readonly property var presets: [
        {
            id: "quality",
            name: qsTr("Quality"),
            icon: "auto_awesome",
            description: qsTr("Every effect on: transparency, animations, visualizer and the compositor's blur"),
            warning: qsTr("This turns on the shell's transparency, animations, visualizer and the compositor's blur and animations."),
            values: {
                transparency: true,
                transparencyBase: 0.85,
                blur: false,
                blurMask: false,
                animations: true,
                visualiser: true,
                snowfall: true,
                overviewBlur: true,
                overviewWallpaperBlur: true,
                lockBlur: true,
                dockMagnification: true,
                panelTransparency: true,
                ambientColor: true,
                onlyRunWidgetsWhenVisible: false,
                system: true
            }
        },
        {
            id: "performance",
            name: qsTr("Performance"),
            icon: "speed",
            description: qsTr("Transparency, blur, animations, visualizer and overlay effects off, widgets pause when hidden"),
            warning: qsTr("This turns off transparency, blur, animations, the visualizer and the compositor's effects, and pauses desktop widgets while the desktop is covered."),
            values: {
                transparency: false,
                transparencyBase: 1,
                blur: false,
                blurMask: false,
                animations: false,
                visualiser: false,
                snowfall: false,
                overviewBlur: false,
                overviewWallpaperBlur: false,
                lockBlur: false,
                dockMagnification: false,
                panelTransparency: false,
                ambientColor: false,
                onlyRunWidgetsWhenVisible: true,
                system: false
            }
        }
    ]

    function presetById(id: string): var {
        return root.presets.find(preset => preset.id === id) ?? null;
    }

    function isActive(id: string): bool {
        return root.activePreset === id;
    }

    function capture(): void {
        const values = {};
        for (const setting of root.settings)
            values[setting.id] = setting.get();
        root.snapshot = values;
        root.hasSnapshot = true;
    }

    function applyPreset(id: string): void {
        const preset = root.presetById(id);
        if (!preset || root.blocked)
            return;
        if (!root.hasSnapshot)
            root.capture();
        for (const setting of root.settings) {
            const value = preset.values[setting.id];
            if (value !== undefined)
                setting.set(value);
        }
        GlobalConfig.save();
        root.activePreset = id;
        root.save();
        root.applySystem(preset.values.system === true);
    }

    function restore(): void {
        if (!root.hasSnapshot)
            return;
        for (const setting of root.settings) {
            const value = root.snapshot[setting.id];
            if (value !== undefined)
                setting.set(value);
        }
        GlobalConfig.save();
        root.activePreset = "";
        root.hasSnapshot = false;
        root.snapshot = ({});
        storage.setText("{}");
        root.restoreSystem();
    }

    function save(): void {
        storage.setText(JSON.stringify({
            preset: root.activePreset,
            settings: root.snapshot
        }));
    }

    function load(text: string): void {
        let data = null;
        try {
            data = JSON.parse(text || "{}");
        } catch (e) {
            return;
        }
        if (!data || !data.settings || typeof data.settings !== "object")
            return;
        root.snapshot = data.settings;
        root.hasSnapshot = true;
        root.activePreset = typeof data.preset === "string" ? data.preset : "";
    }

    function applySystem(visuals: bool): void {
        if (root.onHyprland) {
            Kwin.extras.applyOptions({
                "animations:enabled": visuals ? 1 : 0,
                "decoration:blur:enabled": visuals ? 1 : 0
            });
            return;
        }
        systemProcess.mode = "apply";
        systemProcess.visuals = visuals;
        systemProcess.running = true;
    }

    function restoreSystem(): void {
        if (root.onHyprland) {
            Kwin.extras.message("reload");
            return;
        }
        systemProcess.mode = "restore";
        systemProcess.running = true;
    }

    /// KWin's settings live in two files, and the previous values are kept in a
    /// state file so a restore still works after a shell restart. Hyprland's
    /// keywords are runtime-only, so its restore is a reload of the user's config.

    Process {
        id: systemProcess

        property string mode: "apply"
        property bool visuals: true
        property string statePath: root.kwinStatePath

        command: ["sh", "-c", root.systemScript, "--", statePath, mode, visuals ? "1" : "0"]
        running: false

        onExited: systemProcess.running = false
    }

    FileView {
        id: storage

        path: root.snapshotPath
        printErrors: false

        onLoaded: root.load(storage.text())
    }
}
