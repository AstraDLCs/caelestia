pragma Singleton

import QtQuick
import Quickshell
import "../modules/nexus/common/PluginManifest.js" as Manifest

// The documented way for a plugin to reach the shell. A plugin runs inside the shell's own
// process, so this is a contract rather than a wall: everything here checks the plugin's
// declared capabilities, and anything a plugin reaches around is outside what the manifest
// promised the reader.
QtObject {
    id: root

    function manifestOf(pluginId): var {
        return PluginLoader.pluginById(pluginId);
    }

    function may(pluginId, capability): bool {
        const manifest = root.manifestOf(pluginId);
        if (manifest === null) {
            console.log("PluginApi: no plugin is loaded as", pluginId);
            return false;
        }
        return Manifest.may(manifest, capability);
    }

    function _refuse(pluginId, capability, call): bool {
        console.log("PluginApi:", pluginId, "called", call, "without the", capability, "capability");
        return false;
    }

    function _strings(list): bool {
        if (list === undefined || list === null || list.length === 0)
            return false;
        for (let i = 0; i < list.length; i++) {
            if (typeof list[i] !== "string" || list[i] === "")
                return false;
        }
        return true;
    }

    function run(pluginId, command): bool {
        if (!root.may(pluginId, "process"))
            return root._refuse(pluginId, "process", "run()");
        if (!root._strings(command))
            return false;
        Quickshell.execDetached(command);
        return true;
    }

    function openUrl(pluginId, url): bool {
        if (!root.may(pluginId, "process"))
            return root._refuse(pluginId, "process", "openUrl()");
        if (typeof url !== "string" || !/^https?:\/\//i.test(url))
            return false;
        Qt.openUrlExternally(url);
        return true;
    }

    function copy(pluginId, text): bool {
        if (!root.may(pluginId, "clipboard"))
            return root._refuse(pluginId, "clipboard", "copy()");
        if (typeof text !== "string" || text === "")
            return false;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "--", text]);
        return true;
    }

    function notify(pluginId, title, body, icon): bool {
        if (!root.may(pluginId, "notify"))
            return root._refuse(pluginId, "notify", "notify()");
        if (typeof title !== "string" || title === "")
            return false;
        const args = ["notify-send"];
        if (typeof icon === "string" && icon !== "")
            args.push("-i", icon);
        args.push("--", title, typeof body === "string" ? body : "");
        Quickshell.execDetached(args);
        return true;
    }
}
