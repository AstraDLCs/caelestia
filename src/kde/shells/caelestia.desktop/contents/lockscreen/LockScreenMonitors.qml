pragma Singleton

import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

// One query per greeter process: every screen view shares this singleton, so reading the
// config and the KScreen layout happens once instead of once per output.
QtObject {
    id: root

    property string configuredOutput: "primary"
    property var outputs: []
    property bool configLoaded: false
    property bool layoutLoaded: false

    readonly property bool resolved: root.configLoaded && root.layoutLoaded
    readonly property bool hasOutputInfo: root.outputs.some(output => output && output.enabled)
    readonly property string primaryOutputName: {
        const enabled = root.outputs.filter(output => output && output.enabled);
        const primary = enabled.find(output => output.priority === 1);
        return (primary || enabled[0] || { name: "" }).name || "";
    }
    readonly property string targetOutputName: {
        if (root.configuredOutput === "all")
            return "";
        if (root.configuredOutput === "primary")
            return root.primaryOutputName;
        const chosen = root.outputs.find(output => output && output.enabled && output.name === root.configuredOutput);
        return chosen ? chosen.name : root.primaryOutputName;
    }

    function outputNameAt(screenName: string, screenX: real, screenY: real): string {
        if (screenName && screenName.length > 0) {
            const named = root.outputs.find(output => output && output.enabled && output.name === screenName);
            if (named)
                return named.name;
        }
        const matched = root.outputs.find(output =>
            output && output.enabled && output.pos
            && Math.abs(output.pos.x - screenX) <= 2
            && Math.abs(output.pos.y - screenY) <= 2);
        return matched ? matched.name : "";
    }

    function showsOn(screenName: string, screenX: real, screenY: real): bool {
        if (!root.resolved)
            return false;
        if (root.configuredOutput === "all")
            return true;
        // If the layout could not be read, no target resolves, or this view cannot be
        // matched to an output, show the login UI everywhere rather than leave the
        // session locked with no prompt.
        if (!root.hasOutputInfo || root.targetOutputName.length === 0)
            return true;
        const here = root.outputNameAt(screenName, screenX, screenY);
        return here.length === 0 || here === root.targetOutputName;
    }

    property var configLoader: Plasma5Support.DataSource {
        engine: "executable"
        connectedSources: ["kreadconfig6 --file kscreenlockerrc --group Greeter --key LockScreenDisplay 2>/dev/null"]
        onNewData: (source, data) => {
            const name = (data["stdout"] || "").trim();
            disconnectSource(source);
            if (name.length > 0)
                root.configuredOutput = name;
            root.configLoaded = true;
        }
    }

    property var layoutLoader: Plasma5Support.DataSource {
        engine: "executable"
        connectedSources: ["kscreen-doctor -j 2>/dev/null"]
        onNewData: (source, data) => {
            const stdout = data["stdout"] || "";
            disconnectSource(source);
            try {
                const parsed = JSON.parse(stdout);
                root.outputs = Array.isArray(parsed.outputs) ? parsed.outputs : [];
            } catch (e) {
                root.outputs = [];
            }
            root.layoutLoaded = true;
        }
    }

    property Timer fallbackTimer: Timer {
        interval: 1200
        running: !root.resolved
        onTriggered: {
            if (!root.configLoaded)
                root.configLoaded = true;
            if (!root.layoutLoaded)
                root.layoutLoaded = true;
        }
    }
}
