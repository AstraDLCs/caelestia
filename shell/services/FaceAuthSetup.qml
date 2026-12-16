pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    enum State {
        Unknown,
        Ready,
        NeedsSetup,
        Unavailable,
        Blocked
    }

    readonly property string script: PrivilegedHelpers.path("face_auth_setup.sh")
    readonly property bool canElevate: root.script !== ""

    property string provider: "howdy"
    property int state: FaceAuthSetup.State.Unknown
    property bool busy: false
    property string message: ""
    property string pamProvider: ""
    property bool pamManaged: false
    property bool kscreenlockerEnabled: false
    property bool howdyInstalled: false
    property bool visageInstalled: false
    property bool autoRun: false
    property bool lastRunSucceeded: false

    readonly property bool ready: root.state === FaceAuthSetup.State.Ready
    readonly property bool needsSetup: root.state === FaceAuthSetup.State.NeedsSetup
    readonly property bool providerAvailable: root.provider === "visage" ? root.visageInstalled : root.howdyInstalled
    readonly property string providerLabel: root.provider === "visage" ? "Visage" : "Howdy"

    readonly property string status: {
        if (root.message !== "")
            return root.message;
        if (root.ready)
            return qsTr("Face authentication is ready for %1").arg(root.providerLabel);
        if (root.state === FaceAuthSetup.State.Unavailable)
            return qsTr("Install %1 to use face unlock").arg(root.providerLabel);
        if (root.state === FaceAuthSetup.State.Blocked)
            return qsTr("A custom /etc/pam.d/kde-face is in use");
        if (root.busy)
            return qsTr("Checking face authentication…");
        return qsTr("Set up face authentication for %1").arg(root.providerLabel);
    }

    signal reported()

    function normalizeProvider(value: string): string {
        return String(value).toLowerCase() === "visage" ? "visage" : "howdy";
    }

    function resetStatus(): void {
        root.howdyInstalled = false;
        root.visageInstalled = false;
        root.pamProvider = "";
        root.pamManaged = false;
        root.kscreenlockerEnabled = false;
    }

    function check(provider: string): void {
        if (provider !== undefined && provider !== null && provider !== "")
            root.provider = root.normalizeProvider(provider);

        if (root.busy)
            return;

        root.state = FaceAuthSetup.State.Unknown;
        if (!root.canElevate) {
            root.state = FaceAuthSetup.State.Blocked;
            if (root.message === "")
                root.message = qsTr("Face authentication's setup helper is missing; reinstall Caelestia to restore it");
            root.reported();
            return;
        }

        root.busy = true;
        root.resetStatus();
        statusProc.running = true;
    }

    function sync(provider: string): void {
        root.provider = root.normalizeProvider(provider);
        root.message = "";
        root.autoRun = true;
        root.enableKscreenlocker();
    }

    function enableKscreenlocker(): void {
        if (root.busy)
            return;
        root.busy = true;
        root.message = "";
        faceConfigWriter.running = true;
    }

    function run(): void {
        if (root.busy)
            return;

        if (!root.canElevate) {
            root.message = qsTr("Face authentication's setup helper is missing; reinstall Caelestia to restore it");
            return;
        }

        root.busy = true;
        root.message = qsTr("Waiting for administrator rights…");
        root.lastRunSucceeded = false;
        setupProc.running = true;
    }

    Component.onCompleted: {
        if (PrivilegedHelpers.resolved)
            root.check(root.provider);
    }

    Connections {
        function onResolvedChanged() {
            if (PrivilegedHelpers.resolved && !root.busy && root.state === FaceAuthSetup.State.Unknown)
                root.check(root.provider);
        }

        target: PrivilegedHelpers
    }

    Process {
        id: statusProc

        command: ["/bin/bash", root.script, "--status"]
        stdout: SplitParser {
            onRead: line => {
                const split = line.indexOf("=");
                if (split < 1)
                    return;

                const key = line.slice(0, split);
                const value = line.slice(split + 1).trim();
                if (key === "HOWDY")
                    root.howdyInstalled = value === "installed";
                else if (key === "VISAGE")
                    root.visageInstalled = value === "installed";
                else if (key === "PAM")
                    root.pamProvider = value;
                else if (key === "PAM_MANAGED")
                    root.pamManaged = value === "yes";
                else if (key === "FACE")
                    root.kscreenlockerEnabled = value === "yes";
            }
        }
        onExited: code => {
            root.busy = false;

            if (code !== 0) {
                root.state = FaceAuthSetup.State.Unknown;
                if (root.message === "")
                    root.message = qsTr("Face authentication's system setup helper could not be run");
            } else {
                const matches = root.pamProvider === root.provider;
                const unmanagedConflict = root.pamProvider !== ""
                    && root.pamProvider !== "missing" && root.pamProvider !== "other"
                    && !matches && !root.pamManaged;
                const otherConflict = root.pamProvider === "other" && !root.pamManaged;
                if (!root.providerAvailable)
                    root.state = FaceAuthSetup.State.Unavailable;
                else if (matches && root.kscreenlockerEnabled)
                    root.state = FaceAuthSetup.State.Ready;
                else if (unmanagedConflict || otherConflict)
                    root.state = FaceAuthSetup.State.Blocked;
                else
                    root.state = FaceAuthSetup.State.NeedsSetup;

                if (root.state === FaceAuthSetup.State.Ready && root.lastRunSucceeded)
                    root.message = "";
                else if (root.lastRunSucceeded && root.message === "")
                    root.message = qsTr("Setup ran, but face authentication is still not ready");
            }

            const shouldAutoRun = root.autoRun && root.state === FaceAuthSetup.State.NeedsSetup;
            root.autoRun = false;
            root.lastRunSucceeded = false;
            root.reported();
            if (shouldAutoRun)
                root.run();
        }
    }

    Process {
        id: setupProc

        command: ["/usr/bin/pkexec", "/bin/bash", root.script, "--provider", root.provider]
        stderr: SplitParser {
            onRead: line => {
                const said = line.trim();
                if (said !== "")
                    root.message = said;
            }
        }
        onExited: code => {
            root.lastRunSucceeded = code === 0;

            if (code === 126 || code === 127)
                root.message = qsTr("Administrator rights were refused");
            else if (code !== 0 && root.message === "")
                root.message = qsTr("Face authentication setup failed (%1)").arg(code);
            else if (code === 0)
                root.message = "";

            root.autoRun = false;
            if (code === 0 && !root.kscreenlockerEnabled) {
                root.busy = true;
                faceConfigWriter.running = true;
                return;
            }
            root.busy = false;
            root.check();
        }
    }

    Process {
        id: faceConfigWriter

        command: ["kwriteconfig6", "--file", "kscreenlockerrc", "--group", "Authenticators", "--key", "Face", "true"]
        onExited: code => {
            root.busy = false;
            if (code !== 0 && root.message === "")
                root.message = qsTr("Could not enable face authentication for the lock screen (%1)").arg(code);
            root.check();
        }
    }
}
