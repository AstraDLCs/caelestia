pragma Singleton
pragma ComponentBehavior: Bound

import ".."
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services
import qs.utils

Searcher {
    id: root

    property string currentScheme: SchemeLoader.currentScheme
    property string currentVariant: SchemeLoader.currentVariant
    property var lightSchemes: []
    property var darkSchemes: []
    property bool flatLoaded: false
    property bool flatFailed: false

    function transformSearch(search: string): string {
        return search.slice(`${GlobalConfig.launcher.actionPrefix}scheme `.length);
    }

    function selector(item: var): string {
        return `${item.name} ${item.flavour}`;
    }

    function reload(): void {
        SchemeLoader.reloadCurrent();
    }

    function ensureFlatSchemes(): void {
        if (root.flatLoaded || flatSchemeProc.running)
            return;
        root.flatFailed = false;
        flatSchemeProc.running = true;
    }

    function parseFlatSchemes(json: string): bool {
        const light = [];
        const dark = [];
        try {
            const entries = JSON.parse(json);
            if (!Array.isArray(entries))
                return false;
            for (const s of entries) {
                if (!s || typeof s !== "object")
                    continue;
                const entry = { name: s.name, flavour: s.flavour, mode: s.mode, colours: s.colours };
                if (String(s.mode).toLowerCase().includes("light"))
                    light.push(entry);
                else
                    dark.push(entry);
            }
        } catch (e) {
            return false;
        }
        root.lightSchemes = light;
        root.darkSchemes = dark;
        root.flatLoaded = true;
        root.flatFailed = false;
        return true;
    }

    list: schemes.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.schemes
    keys: ["name", "flavour"]
    weights: [0.9, 0.1]

    Variants {
        id: schemes

        model: SchemeLoader.schemes

        Scheme {}
    }

    Process {
        id: flatSchemeProc

        command: ["caelestia", "scheme", "list", "--flat"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.parseFlatSchemes(text))
                    root.flatFailed = true;
            }
        }
        onExited: code => {
            if (code !== 0 && !root.flatLoaded)
                root.flatFailed = true;
        }
    }

    component Scheme: QtObject {
        required property var modelData
        readonly property string name: modelData.name
        readonly property string flavour: modelData.flavour
        readonly property var colours: modelData.colours

        function onClicked(list: var): void {
            if (list) {
                list.visibilities.launcher = false;
            }
            Quickshell.execDetached(["caelestia", "scheme", "set", "-n", name, "-f", flavour]);
        }
    }
}
