pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Services.QuickShare
import qs.utils

/// `scripts/quickshare_setup.sh` answers for both, as a report and as a privileged run.
/// This is where that conversation lives, so that the switch and the Settings row can
/// read an answer instead of assembling one.
Singleton {
    id: root

    enum State {
        Unknown,
        Ready,
        /// Something is missing that a privileged run can put right.
        NeedsSetup,
        /// The report could not say: ufw cannot be read without root, or the helper did
        /// not answer at all.
        Unverified
    }

    readonly property string script: PrivilegedHelpers.path("quickshare_setup.sh")
    readonly property bool canElevate: root.script !== ""

    property int state: QuickShareSetup.State.Unknown
    /// Whether a report or a privileged run is in flight.
    property bool busy: false
    /// The one line the flow has to say for itself: what a run is doing, what it said, or
    /// what the last report could not settle. Empty when it has nothing to add.
    property string message: ""
    /// Whether that run exited cleanly, which is what a report that cannot see the port
    /// has to be read against.
    property bool lastRunSucceeded: false

    readonly property bool ready: root.state === QuickShareSetup.State.Ready
    readonly property bool needsSetup: root.state === QuickShareSetup.State.NeedsSetup

    readonly property string status: {
        if (root.message !== "")
            return root.message;
        if (root.ready)
            return qsTr("Avahi and the transfer port are ready");
        if (root.state === QuickShareSetup.State.Unverified)
            return qsTr("The transfer port could not be confirmed");
        if (root.busy)
            return qsTr("Asking the system…");
        return qsTr("Starts the Avahi daemon and opens the transfer port in the firewall");
    }

    /// Emitted once a report has been read and `state` has settled with it, so that
    /// whoever asked can act on a final answer rather than a half-read one.
    signal reported()

    function check(): void {
        if (root.busy)
            return;

        root.state = QuickShareSetup.State.Unknown;

        // Without a helper there is nothing to ask, and saying so is better than leaving
        // the row looking like it is still waiting for an answer.
        if (!root.canElevate) {
            root.state = QuickShareSetup.State.Unverified;
            if (root.message === "")
                root.message = qsTr("Quick Share's setup helper is missing; reinstall Caelestia to restore it");
            root.reported();
            return;
        }

        root.busy = true;
        reportProc.running = true;
    }

    function run(): void {
        if (root.busy)
            return;

        if (!root.canElevate) {
            root.message = qsTr("Quick Share's setup helper is missing; reinstall Caelestia to restore it");
            return;
        }

        root.busy = true;
        root.message = qsTr("Waiting for administrator rights…");
        root.lastRunSucceeded = false;
        setupProc.running = true;
    }

    Process {
        id: reportProc

        command: ["/bin/bash", root.script, "--status", "--port", String(QuickShareService.listenPort)]
        stdout: SplitParser {
            onRead: line => {
                if (!line.startsWith("SETUP="))
                    return;

                switch (line.slice(6).trim()) {
                case "ok":
                    root.state = QuickShareSetup.State.Ready;
                    root.message = "";
                    break;
                case "needed":
                    root.state = QuickShareSetup.State.NeedsSetup;
                    break;
                default:
                    root.state = QuickShareSetup.State.Unverified;
                    break;
                }
            }
        }
        onExited: code => {
            root.busy = false;

            if (code !== 0 || root.state === QuickShareSetup.State.Unknown) {
                root.state = QuickShareSetup.State.Unverified;
                if (root.message === "" && !root.lastRunSucceeded)
                    root.message = qsTr("Quick Share's system setup helper could not be run");
            }

            // A run that exited cleanly is the only thing that can vouch for a port the
            // report cannot see, so the row says it happened rather than staying silent.
            if (root.lastRunSucceeded) {
                root.lastRunSucceeded = false;
                if (root.state === QuickShareSetup.State.NeedsSetup)
                    root.message = qsTr("Setup ran, but the port is still blocked");
                else if (root.state !== QuickShareSetup.State.Ready)
                    root.message = qsTr("Setup ran; the port cannot be checked again without root");
            }

            root.reported();
        }
    }

    Process {
        id: setupProc

        // Both programs by absolute path. `pkexec` is what asks polkit for the privilege, and
        // `bash` is what runs the helper; a copy of either dropped in a directory this user
        // can write would be the thing standing between the prompt and the work.
        command: ["/usr/bin/pkexec", "/bin/bash", root.script, "--port", String(QuickShareService.listenPort)]
        stderr: SplitParser {
            onRead: line => {
                const said = line.trim();
                if (said !== "")
                    root.message = said;
            }
        }
        onExited: code => {
            root.busy = false;
            root.lastRunSucceeded = code === 0;

            if (code === 126 || code === 127)
                root.message = qsTr("Administrator rights were refused");
            else if (code !== 0 && root.message === "")
                root.message = qsTr("Setup failed (%1)").arg(code);

            root.check();
        }
    }
}
