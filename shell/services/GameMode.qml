pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia
import Caelestia.Config
import qs.services
import qs.utils

Singleton {
    id: root

    property alias enabled: props.enabled

    readonly property bool onHyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")

    property alias autoEnabled: props.autoEnabled

    readonly property var _windows: Kwin.windowList

    readonly property bool _windowRuleMatched: {
        if (!GlobalConfig.utilities.gameMode.autoEnable)
            return false;
        const wins = root._windows || [];
        for (let i = 0; i < wins.length; i++)
            if (root._matchesRule(wins[i]))
                return true;
        return false;
    }

    // CachyOS's game-performance wrapper (`game-performance %command%`) runs the game
    // under `powerprofilesctl launch`, which holds the performance profile in
    // power-profiles-daemon for as long as the game runs. That hold is CachyOS's
    // "game mode": follow it. Only its own reason is matched, so a performance hold
    // taken by anything else (a manual switch, another tool) does not count.
    readonly property string cachyHoldReason: "CachyOS game-performance"
    readonly property bool cachyGameModeActive: {
        if (!GlobalConfig.utilities.gameMode.autoEnable)
            return false;
        const holds = PowerProfiles.holds || [];
        for (let i = 0; i < holds.length; i++)
            if (String(holds[i].reason || "").indexOf(root.cachyHoldReason) !== -1)
                return true;
        return false;
    }

    // Triggers that enable Game Mode for the whole session, unlike the session
    // helper, which names a single output.
    readonly property bool _globalAutoTrigger: _windowRuleMatched || cachyGameModeActive
    readonly property bool _wantAuto: _globalAutoTrigger || gameOutput.active

    property alias _autoSuppressed: props.autoSuppressed
    property bool _propsLoaded: false
    readonly property bool _ready: _propsLoaded && (gameOutput.initialized || !Quickshell.env("XDG_RUNTIME_DIR"))
    readonly property bool applyingEffects: effects.running

    /// Whether a covered surface on `output` may be unmapped to save GPU memory.
    function releaseGraphicsOn(output: string): bool {
        if (!enabled)
            return false;
        if (!autoEnabled || _globalAutoTrigger)
            return true;
        return gameOutput.active && gameOutput.output === output;
    }

    function _matchesRule(w): bool {
        const rules = GlobalConfig.utilities.gameMode.autoEnableRegexes || [];
        if (rules.length === 0 || !w)
            return false;
        const fields = [w.class || "", w.initialClass || "", w.title || ""];
        for (let i = 0; i < rules.length; i++) {
            const rule = String(rules[i] || "");
            if (rule === "")
                continue;
            for (let f = 0; f < fields.length; f++) {
                if (fields[f] === rule)
                    return true;
                try {
                    if (new RegExp(rule).test(fields[f]))
                        return true;
                } catch (e) {
                }
            }
        }
        return false;
    }

    function _updateAuto(): void {
        if (!root._wantAuto) {
            root._autoSuppressed = false;
            if (root.enabled && root.autoEnabled)
                root.enabled = false;
        } else if (!root.enabled && !root._autoSuppressed) {
            root.autoEnabled = true;
            root.enabled = true;
        }
    }

    on_WantAutoChanged: {
        if (_ready)
            _updateAuto();
    }

    // A reload restores manual suppression before the asynchronous output read
    // completes. An unread file must not look like the end of the game.
    on_ReadyChanged: {
        if (!_ready)
            return;
        const wasEnabled = enabled;
        _updateAuto();
        if (!wasEnabled && !enabled)
            stateRecovery.path = `${Paths.cache}/gamemode-state`;
    }

    function setDynamicConfs(): void {
        const gm = GlobalConfig.utilities.gameMode;
        const options = { "general:allow_tearing": 1 };
        if (gm.disableHyprlandAnimations)
            options["animations:enabled"] = 0;
        if (gm.disableHyprlandShadows)
            options["decoration:shadow:enabled"] = 0;
        if (gm.disableHyprlandBlur)
            options["decoration:blur:enabled"] = 0;
        if (gm.disableHyprlandGaps) {
            options["general:gaps_in"] = 0;
            options["general:gaps_out"] = 0;
            options["general:border_size"] = 1;
            options["decoration:rounding"] = 0;
        }
        if (gm.disableWindowTransparency) {
            options["decoration:active_opacity"] = 1;
            options["decoration:inactive_opacity"] = 1;
        }
        Kwin.extras.applyOptions(options);
    }

    function applyKwin(enable: bool): void {
        if (effects.running)
            return;
        effects.enabling = enable;
        const stateFile = `${Paths.cache}/gamemode-state`;
        if (enable) {
            effects.command = ["sh", "-c",
                'p=$1; ' +
                '[ -e "$p" ] || { ' +
                'prevBlur="$(kreadconfig6 --file kwinrc --group Plugins --key blurEnabled --default true)"; ' +
                'prevAnim="$(kreadconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --default 1)"; ' +
                'mkdir -p "$(dirname "$p")"; printf "%s\\n%s\\n" "$prevBlur" "$prevAnim" > "$p"; }; ' +
                'kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled false; ' +
                'kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify 0; ' +
                'qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1', "gamemode", stateFile];
        } else {
            effects.command = ["sh", "-c",
                'p=$1; ' +
                '[ -e "$p" ] || exit 0; ' +
                'blur="$(sed -n 1p "$p" 2>/dev/null)"; anim="$(sed -n 2p "$p" 2>/dev/null)"; ' +
                '[ -n "$blur" ] || blur=true; [ -n "$anim" ] || anim=1; ' +
                'kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled "$blur"; ' +
                'kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor --notify "$anim"; ' +
                'rm -f "$p"; ' +
                'qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1', "gamemode", stateFile];
        }
        effects.running = true;
    }

    onEnabledChanged: {
        if (!enabled) {
            root.autoEnabled = false;
            if (root._wantAuto)
                root._autoSuppressed = true;
        } else {
            root._autoSuppressed = false;
        }

        if (enabled) {
            if (root.onHyprland)
                setDynamicConfs();
            else
                applyKwin(true);

            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(qsTr("Game mode enabled"),
                    root.onHyprland ? qsTr("Disabled Hyprland animations, blur, gaps and shadows")
                                    : qsTr("Paused video wallpaper, disabled blur and animations"), "gamepad");
        } else {
            if (root.onHyprland)
                Kwin.extras.message("reload");
            else
                applyKwin(false);

            if (GlobalConfig.utilities.toasts.gameModeChanged)
                Toaster.toast(qsTr("Game mode disabled"),
                    root.onHyprland ? qsTr("Hyprland settings restored") : qsTr("Desktop effects restored"), "gamepad");
        }
    }

    PersistentProperties {
        id: props

        property bool enabled: false
        property bool autoEnabled: false
        property bool autoSuppressed: false

        reloadableId: "gameMode"

        onLoaded: root._propsLoaded = true
    }

    // Snapshot and restore must never race. Coalesce any changes during the
    // current operation and apply the latest request after it completes.
    Process {
        id: effects

        property bool enabling

        onExited: {
            if (enabling !== root.enabled)
                root.applyKwin(root.enabled);
        }
    }

    // A session helper can name the output hosting a game. Removing its file
    // ends only this trigger, leaving manual mode and other triggers alone.
    FileView {
        id: gameOutput

        property bool initialized: false
        property string output: ""
        readonly property bool active: GlobalConfig.utilities.gameMode.autoEnable && output !== ""
            && Quickshell.screens.some(s => s.name === output)

        path: Quickshell.env("XDG_RUNTIME_DIR") ? Quickshell.env("XDG_RUNTIME_DIR") + "/caelestia-game-output" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            output = text().trim();
            initialized = true;
        }
        onLoadFailed: {
            output = "";
            initialized = true;
        }
    }

    FileView {
        id: stateRecovery

        path: ""
        printErrors: false
        onLoaded: {
            if (props.enabled)
                return;
            if (root.onHyprland) {
                Quickshell.execDetached(["rm", "-f", `${Paths.cache}/gamemode-state`]);
            } else {
                root.applyKwin(false);
            }
        }
    }

    Connections {
        function onConfigReloaded(): void {
            if (props.enabled)
                root.setDynamicConfs();
        }

        target: Kwin
    }

    IpcHandler {
        function isEnabled(): bool {
            return props.enabled;
        }

        function toggle(): void {
            props.enabled = !props.enabled;
        }

        function enable(): void {
            props.enabled = true;
        }

        function disable(): void {
            props.enabled = false;
        }

        target: "gameMode"
    }
}
