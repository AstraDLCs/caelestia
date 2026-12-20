pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import qs.services.api
import qs.utils
import "../modules/nexus/common/PluginManifest.js" as Manifest
import "../modules/nexus/common/PluginCapabilities.js" as Capabilities

Item {
    id: root

    // The wrapper exports CAELESTIA_SAFE_MODE from the health record. A native crash loop
    // is found by the shell itself (no wrapper runs on the crash reporter's relaunch), so
    // that case has to be able to leave plugins out in the running process too.
    property bool forcedSafeMode: false
    readonly property bool safeMode: Quickshell.env("CAELESTIA_SAFE_MODE") === "1" || root.forcedSafeMode

    property var plugins: []
    property bool loaded: false

    property var pluginInstances: ({})
    readonly property int loadedCount: Object.keys(pluginInstances).length

    readonly property int enabledCount: root.plugins.filter(plugin => plugin.enabled && (plugin.type === "quickshell" || plugin.type === "kwineffect")).length

    // What failed to load, by plugin id or name: a manifest that could not be read, or a
    // component that did not compile. The Plugins page and the health page read this so a
    // broken plugin is named instead of only logged.
    property var loadErrors: ({})

    // The last plugin the person switched on. When the shell had to enter safe mode, this
    // is the one change that was made just before things broke, so it is the first suspect.
    property string lastEnabledId: root.pluginSettings.lastEnabledId || ""
    property double lastEnabledAt: Number(root.pluginSettings.lastEnabledAt || 0)

    // A load that is asked for while one is running is remembered, not dropped: dropping it left
    // `loaded` false for ever and the page showing placeholders with nothing behind them.
    property bool _loading: false
    property bool _again: false

    property Settings pluginSettings: Settings {
        property var disabledPlugins: []
        property var consented: []
        property string lastEnabledId: ""
        property double lastEnabledAt: 0

        category: "Plugins"
    }

    signal pluginsReloaded()

    function errorFor(idOrName): string {
        return root.loadErrors[idOrName] || "";
    }

    function lastEnabledPlugin(): var {
        return root.lastEnabledId === "" ? null : root.pluginById(root.lastEnabledId);
    }

    function enterSafeMode(): void {
        if (root.forcedSafeMode)
            return;
        root.forcedSafeMode = true;
        root._apply();
    }

    function pluginById(idOrName): var {
        for (const plugin of root.plugins) {
            if (plugin.id === idOrName || plugin.name === idOrName)
                return plugin;
        }
        return null;
    }

    function settingsSchemaFor(idOrName): var {
        const plugin = root.pluginById(idOrName);
        return plugin === null ? [] : plugin.settings;
    }

    function capabilitySummaryFor(idOrName): string {
        const plugin = root.pluginById(idOrName);
        return plugin === null ? "" : Capabilities.summary(plugin.capabilities);
    }

    // Consent is remembered against the capabilities it was given for, so a version that asks
    // for more asks again rather than inheriting an answer nobody gave it.
    function consentSignature(plugin): string {
        return plugin.id + "|" + plugin.capabilities.slice().sort().join(",");
    }

    function needsConsent(plugin): bool {
        if (plugin === null || plugin.capabilities.length === 0)
            return false;
        return (root.pluginSettings.consented || []).indexOf(root.consentSignature(plugin)) === -1;
    }

    function consent(plugin): void {
        const signature = root.consentSignature(plugin);
        const consented = (root.pluginSettings.consented || []).slice();
        if (consented.indexOf(signature) === -1)
            consented.push(signature);
        root.pluginSettings.consented = consented;
    }

    function _parse(record): var {
        if (typeof record.manifest !== "string" || record.manifest === "")
            return null;
        try {
            return JSON.parse(record.manifest);
        } catch (error) {
            console.log("Plugin manifest is not JSON:", record.path, "" + error);
            return null;
        }
    }

    function _setLoadError(key: string, message: string): void {
        const next = Object.assign({}, root.loadErrors);
        if (message === "")
            delete next[key];
        else
            next[key] = message;
        if (JSON.stringify(next) === JSON.stringify(root.loadErrors))
            return;
        root.loadErrors = next;
    }

    // One read, one result. The list arrives with its manifests, so nothing is left half-applied
    // waiting for a per-file signal: a plugin folder that cannot be read is reported and skipped,
    // and the rest of the list still becomes the list the shell runs.
    function _read(records): void {
        const disabled = root.pluginSettings.disabledPlugins || [];
        const next = [];
        // Rebuilt from scratch on every read: a plugin whose manifest was fixed in place must
        // not keep the failure the earlier read recorded for it.
        const errors = {};
        for (const record of records) {
            const parsed = root._parse(record);
            const entry = parsed === null ? null : Manifest.normalize(parsed, record.path, record.source, disabled);
            if (entry === null) {
                // Kept under the name the folder would have loaded as, so a plugin that once
                // loaded and now cannot still has a row to carry the message.
                const key = parsed && (parsed.id || parsed.name) ? String(parsed.id || parsed.name) : record.path;
                errors[key] = parsed === null ? qsTr("The manifest is not valid JSON.") : qsTr("The manifest is missing an id or a name.");
                console.log("Plugin manifest rejected:", record.path);
                continue;
            }
            next.push(entry);
        }
        root.loadErrors = errors;
        root.plugins = next;
        root._apply();
    }

    function _apply(): void {
        for (const key of Object.keys(root.pluginInstances))
            root.unloadPlugin(key);
        BarWidgetRegistry.clear();
        BackgroundWidgetRegistry.clear();
        MenuRegistry.clear();
        CaelestiaApi.plugins.available.clear();

        for (const plugin of root.plugins) {
            const entry = Object.assign({}, plugin);
            entry.settings = (plugin.settings || []).map(field => {
                const copy = Object.assign({}, field);
                delete copy.defaultValue;
                return copy;
            });
            CaelestiaApi.plugins.available.append(entry);
            if (plugin.enabled)
                root.loadPlugin(plugin);
            root._syncSurfaces(plugin, plugin.enabled);
        }

        root.loaded = true;
        root.pluginsReloaded();
    }

    function _syncSurfaces(plugin, enabled): void {
        const key = plugin.id || plugin.name;
        if (key === "")
            return;
        const live = enabled && !root.safeMode;

        if (live && plugin.barWidgets.length > 0)
            BarWidgetRegistry.register(key, plugin.barWidgets);
        else
            BarWidgetRegistry.unregister(key);

        if (live && plugin.backgroundWidgets.length > 0)
            BackgroundWidgetRegistry.register(key, plugin.backgroundWidgets);
        else
            BackgroundWidgetRegistry.unregister(key);

        if (live && plugin.menuItems.length > 0)
            MenuRegistry.register(key, plugin.name, plugin.menuItems, Manifest.may(plugin, "menu"));
        else
            MenuRegistry.unregister(key);
    }

    function loadPlugin(plugin): void {
        if (root.safeMode)
            return;
        const key = plugin.id || plugin.name;
        if (key === "" || root.pluginInstances[key])
            return;
        const url = Manifest.entryUrl(plugin);
        if (url === "")
            return;

        const component = Qt.createComponent(url);
        const finish = () => {
            if (component.status === Component.Ready) {
                const object = component.createObject(root);
                if (object !== null) {
                    root.pluginInstances[key] = object;
                    root.pluginInstances = root.pluginInstances;
                    root._setLoadError(key, "");
                } else {
                    root._setLoadError(key, qsTr("The plugin could not be created."));
                    console.log("Plugin createObject failed:", url);
                }
            } else if (component.status === Component.Error) {
                root._setLoadError(key, component.errorString());
                console.log("Plugin compile error:", url, component.errorString());
            }
        };

        if (component.status === Component.Loading)
            component.statusChanged.connect(finish);
        else
            finish();
    }

    function unloadPlugin(id): void {
        const instance = root.pluginInstances[id];
        if (instance === undefined)
            return;
        instance.destroy();
        delete root.pluginInstances[id];
        root.pluginInstances = root.pluginInstances;
    }

    function setPluginEnabled(idOrName, enable): void {
        const plugin = root.pluginById(idOrName);
        if (plugin === null)
            return;

        let disabled = (root.pluginSettings.disabledPlugins || []).slice();
        if (enable)
            disabled = disabled.filter(value => value !== plugin.id && value !== plugin.name);
        else if (disabled.indexOf(plugin.id) === -1 && disabled.indexOf(plugin.name) === -1)
            disabled.push(plugin.id);
        root.pluginSettings.disabledPlugins = disabled;

        // Remember when a plugin was switched on: if the shell then has to enter safe mode,
        // this is the last change that was made and the first thing to look at.
        if (enable) {
            root.pluginSettings.lastEnabledId = plugin.id || plugin.name;
            root.pluginSettings.lastEnabledAt = Date.now();
        }

        for (const entry of root.plugins) {
            if (entry.id === plugin.id)
                entry.enabled = enable;
        }
        root.plugins = root.plugins.slice();

        for (let i = 0; i < CaelestiaApi.plugins.available.count; i++) {
            if (CaelestiaApi.plugins.available.get(i).id === plugin.id)
                CaelestiaApi.plugins.available.setProperty(i, "enabled", enable);
        }

        if (enable)
            root.loadPlugin(plugin);
        else {
            root.unloadPlugin(plugin.id || plugin.name);
            // The failure was an attempt to load it; once it is off, it is no longer a
            // load error and the health page should stop naming it.
            root._setLoadError(plugin.id || plugin.name, "");
        }
        root._syncSurfaces(plugin, enable);
    }

    /// Unloads and loads one plugin at the state it is already in. This re-runs the component
    /// the shell already compiled, which is what a settings change needs; a file edited on disk
    /// needs `reloadShell()` because QML keeps the compiled copy.
    function reloadPlugin(idOrName): bool {
        const plugin = root.pluginById(idOrName);
        if (plugin === null || !plugin.enabled || root.safeMode)
            return false;
        root.unloadPlugin(plugin.id || plugin.name);
        root.loadPlugin(plugin);
        root._syncSurfaces(plugin, true);
        return true;
    }

    /// Recompiles the shell from disk, which is the only way to pick up an edited plugin file:
    /// QML compiles a component once per URL and keeps it, so unloading and loading the plugin
    /// again would run the code from before the edit. Switching a plugin on and off is live and
    /// does not need this.
    function restartShell(): void {
        Launch.exec(["bash", "-c", `bash "${Quickshell.shellPath("scripts/restart_shell.sh")}"; sleep 1; caelestia shell nexus openPage plugins plugins`]);
    }

    /// A menu entry names a function on the plugin's root item. That is the whole contract:
    /// the entry cannot call anything the plugin did not itself write and expose.
    function invokeMenuItem(pluginId, action): bool {
        const plugin = root.pluginById(pluginId);
        if (plugin === null)
            return false;
        const instance = root.pluginInstances[plugin.id || plugin.name];
        if (instance === undefined || typeof instance[action] !== "function") {
            console.log("PluginLoader:", pluginId, "declares menu action", action, "but its root item has no such function");
            return false;
        }
        instance[action]();
        return true;
    }

    function applySettings(idOrName): void {
        const plugin = root.pluginById(idOrName);
        if (plugin === null)
            return;
        // A disabled plugin is not running, so there is nothing to re-read - and loading it
        // here would start code the person switched off. The reload is named by the id it
        // answers to: handing it the record finds nothing, and the settings wait for a restart.
        root.reloadPlugin(plugin.id || plugin.name);
    }

    function removePluginFromAvailable(idOrName): void {
        const plugin = root.pluginById(idOrName);
        const key = plugin === null ? idOrName : plugin.id;
        root.unloadPlugin(key);
        BarWidgetRegistry.unregister(key);
        BackgroundWidgetRegistry.unregister(key);
        MenuRegistry.unregister(key);

        root.plugins = root.plugins.filter(entry => entry.id !== key);

        for (let i = CaelestiaApi.plugins.available.count - 1; i >= 0; i--) {
            if (CaelestiaApi.plugins.available.get(i).id === key)
                CaelestiaApi.plugins.available.remove(i);
        }
        root.pluginsReloaded();
    }

    // The store hands over a folder it has just written. Re-reading the folder is what installs
    // it, so there is no second way of parsing a manifest. A first install lands switched off:
    // unpacking a plugin is not the same as agreeing to run it. An update replaces the files of a
    // plugin the person already answered for, so their answer is left alone.
    function addPluginToAvailable(id): void {
        const known = root.pluginById(id) !== null;
        root.pluginSettings.disabledPlugins = Manifest.disabledAfterInstall(root.pluginSettings.disabledPlugins || [], id, known);
        root.loadPlugins();
    }

    function loadPlugins(): void {
        if (root.safeMode)
            console.warn("Caelestia safe mode: plugins are not loaded; installed plugins can still be disabled in settings.");
        if (root._loading) {
            root._again = true;
            return;
        }
        root._loading = true;
        root.loaded = false;
        listProcess.running = true;
    }

    Process {
        id: listProcess

        command: ["bash", Quickshell.shellPath("scripts/list-plugins.sh"), Quickshell.shellPath("modules/plugins")]

        stdout: StdioCollector {
            id: listOut
        }
        stderr: StdioCollector {
            id: listErr
        }

        onExited: code => {
            root._loading = false;
            let records = [];
            if (code !== 0) {
                console.log("list-plugins.sh exited with code:", code, listErr.text);
            } else {
                try {
                    records = JSON.parse(listOut.text);
                } catch (error) {
                    console.log("Error parsing plugin list:", error);
                }
            }
            root._read(records);
            if (root._again) {
                root._again = false;
                root.loadPlugins();
            }
        }
    }

    IpcHandler {
        function count(): string {
            return root.enabledCount.toString()
        }

        function reload(id: string): string {
            return root.reloadPlugin(id) ? "ok" : "refused"
        }

        function reloadShell(): void {
            root.restartShell()
        }

        target: "plugins"
    }
}