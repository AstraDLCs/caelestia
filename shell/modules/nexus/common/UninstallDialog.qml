pragma ComponentBehavior: Bound

import QtQuick
import qs.utils
import qs.modules.nexus.common

NexusDialog {
    id: root

    property string state: "probing"
    property string manualCommand: ""

    readonly property bool canRun: root.state === "script" && Launch.terminalAvailable

    destructive: true
    title: qsTr("Uninstall Caelestia?")
    message: {
        if (root.state === "probing")
            return qsTr("Still looking for the uninstaller. Try again in a moment.");
        if (root.state === "script" && !Launch.terminalAvailable)
            return qsTr("No terminal was found to run the uninstaller. Install Konsole or pick a terminal in the shell settings, then try again.");
        if (root.state === "script")
            return qsTr("This opens the uninstaller in a terminal, where it asks for confirmation of its own. It removes the shell, its config files and its services, and can restore your pre-install configuration from a backup.\n\nThe bar disappears while it runs: Plasma's own desktop and panel come back first, so the session stays usable, and a log out afterwards finishes the job.");
        if (root.state === "package")
            return qsTr("This install belongs to a package, so the package manager owns its files. Remove it with:\n\n%1").arg(root.manualCommand);
        return qsTr("No uninstaller script was found and no known package manager owns this install. Remove it the same way you installed it.");
    }
    confirmText: root.canRun ? qsTr("Uninstall") : ""
}
