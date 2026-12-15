pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.services
import qs.utils

// The shell's half of the health ledger. The record itself belongs to
// shell/scripts/shell-health.sh - the autostart wrapper writes the attempts, the unit's
// ExecStopPost writes the outcomes - and this service only reads the files back, writes
// the healthy mark once the shell is up, and runs the two commands the recovery notice
// and the health page offer.
Singleton {
    id: root

    readonly property string helper: Quickshell.shellPath("scripts/shell-health.sh")
    readonly property string configPath: Quickshell.shellPath("shell.qml")
    readonly property string crashesDir: (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/quickshell/crashes"

    // What the launcher had to change for this start: null, or { kind, detail, epoch, ack }.
    property var recovery: null
    // The last run that died: null, or { epoch, result, status, detail }.
    property var crash: null
    // Crash folders the Quickshell crash reporter left, newest first: [{ path, time }].
    property var crashFolders: []
    // Consecutive failed starts, and when the first of them was.
    property int streak: 0
    property double streakFirst: 0
    // The healthy mark from before this start, captured before this start writes its own.
    property double previousHealthy: 0
    // When the shell was last marked healthy, as the ledger has it.
    property double healthyAt: 0
    // The native crash loop check has finished.
    property bool checked: false
    property bool _nativeLoopHandled: false

    // The installed build, for the record and the report.
    property string commit: ""

    readonly property string issueUrl: "https://github.com/caelestia-kde/caelestia/issues/new?template=crash.yml"
    readonly property var lastCrashFolder: root.crashFolders.length > 0 ? root.crashFolders[0] : null

    readonly property bool safeMode: PluginLoader.safeMode
    readonly property bool hasRecovery: root.recovery !== null
    readonly property bool needsRecoveryWindow: root.recovery !== null && !root.recovery.ack

    // The last plugin switched on, when it was switched on close enough to the first
    // failure to be worth naming as the suspect. A native crash loop has no streak, so the
    // recovery record stands in for when the trouble started.
    readonly property var suspect: {
        if (!root.safeMode)
            return null;
        const since = root.streakFirst > 0 ? root.streakFirst : (root.recovery === null ? 0 : root.recovery.epoch);
        if (since <= 0)
            return null;
        const plugin = PluginLoader.lastEnabledPlugin();
        if (plugin === null || PluginLoader.lastEnabledAt <= 0)
            return null;
        return PluginLoader.lastEnabledAt >= since - 86400000 ? plugin : null;
    }

    // A crash after a working shell: the unit restarted it, nothing was taken away, and
    // the only thing to say is that it happened once.
    readonly property bool restartedAfterCrash: {
        if (root.previousHealthy <= 0 || root.crash === null || root.safeMode)
            return false;
        if (root.crash.epoch <= root.previousHealthy)
            return false;
        if (root.recovery !== null && root.recovery.epoch >= root.crash.epoch)
            return false;
        return true;
    }

    signal changed()

    function parseRecovery(text): var {
        const parts = String(text || "").trim().split("|");
        if (parts.length < 4 || parts[0] === "")
            return null;
        return {
            kind: parts[0],
            detail: parts[1],
            epoch: root._number(parts[2]),
            ack: parts[3] === "1"
        };
    }

    function parseCrash(text): var {
        const parts = String(text || "").trim().split("|");
        if (parts.length < 3 || parts[0] === "")
            return null;
        return {
            epoch: root._number(parts[0]),
            result: parts[1],
            status: parts[2],
            detail: parts.slice(3).join("|")
        };
    }

    function _number(value): double {
        const parsed = Number(value);
        return isFinite(parsed) ? parsed : 0;
    }

    function _applyRecovery(text): void {
        root.recovery = root.parseRecovery(text);
        root.changed();
    }

    function _applyCrash(text): void {
        root.crash = root.parseCrash(text);
        root.changed();
    }

    function _applyStreak(text): void {
        const parts = String(text || "").trim().split("|");
        root.streak = root._number(parts[0]);
        root.streakFirst = root._number(parts[1]);
        root.changed();
    }

    function refresh(): void {
        recoveryFile.reload();
        crashFile.reload();
        streakFile.reload();
        healthyFile.reload();
    }

    function runHelper(args): void {
        if (helperProcess.running)
            return;
        helperProcess.command = ["bash", root.helper].concat(args);
        helperProcess.running = true;
    }

    function acknowledge(): void {
        root.runHelper(["ack"]);
    }

    function turnPluginsBackOn(): void {
        Launch.exec([Paths.bin("caelestia"), "safe-mode", "off"]);
    }

    function clearRecord(): void {
        root.runHelper(["clear"]);
    }

    function copyLog(): void {
        if (logProcess.running)
            return;
        logProcess.running = true;
    }

    // The report is assembled here and copied to the clipboard: nothing is sent anywhere by
    // the shell itself, and the issue template is what the pasted text goes into.
    function copyReport(): void {
        if (reportProcess.running)
            return;
        const recovery = root.recovery === null ? "" : `${root.recovery.kind}${root.recovery.detail === "" ? "" : ` (${root.recovery.detail})`}`;
        const what = root.recovery !== null ? root.recovery.kind : (root.crash !== null ? root.crash.result : "unknown");
        const crashLine = root.crash === null ? "" : `${root.crash.result} ${root.crash.status} - ${root.crash.detail}`;
        reportProcess.command = [
            "bash", "-c",
            `set -u
printf '%s\\n' '### Caelestia shell crash report' ''
printf '%s\\n' "- Version: $1 (\${2:-unknown})"
printf '%s\\n' "- Kernel: $(uname -sr 2>/dev/null || echo unknown)"
if [ -r /etc/os-release ]; then
    . /etc/os-release 2>/dev/null || true
    [ -n "\${PRETTY_NAME:-}" ] && printf '%s\\n' "- Distro: $PRETTY_NAME"
fi
printf '%s\\n' "- What happened: \${3:-a crash}" "- Recovery: \${4:-none}" "- Last crash record: \${5:-none}"
if [ -n "$6" ] && [ -r "$6/report.txt" ]; then
    printf '\\n%s\\n' '#### Native crash report'
    printf '%s\\n' '```'
    head -c 6000 "$6/report.txt" 2>/dev/null || true
    printf '\\n%s\\n' '```'
fi
printf '\\n%s\\n' '#### Shell log tail'
printf '%s\\n' '```'
journalctl --user -u caelestia-shell.service -n 60 --no-pager -o cat 2>/dev/null | tail -n 60 || true
printf '%s\\n' '```'`,
            "_",
            CUtils.version ? `v${CUtils.version}` : "unknown",
            root.commit,
            what,
            recovery,
            crashLine,
            root.lastCrashFolder === null ? "" : root.lastCrashFolder.path
        ];
        reportProcess.running = true;
    }

    function openIssue(): void {
        Qt.openUrlExternally(root.issueUrl);
    }

    // The Quickshell crash reporter relaunches the shell itself after a signal crash, so
    // neither the wrapper's ladder nor the unit's ExecStopPost sees those deaths. The crash
    // folders are the only trace left: two of them within a quarter of an hour is a loop,
    // and the shell leaves plugins out for itself rather than crash again.
    function _nativeCrashCheck(): void {
        if (root._nativeLoopHandled || root.safeMode)
            return;
        const cutoff = Date.now() / 1000 - 900;
        var recent = 0;
        for (const folder of root.crashFolders) {
            if (folder.time >= cutoff)
                recent++;
        }
        if (recent < 2)
            return;
        root._nativeLoopHandled = true;
        root.runHelper(["native-loop"]);
        PluginLoader.enterSafeMode();
    }

    Component.onCompleted: {
        // Read synchronously before this start's healthy mark overwrites the record of the
        // start before it: "was the shell working then?" is what tells a restart from a
        // start that never got up.
        root.previousHealthy = root._number(healthyFile.text().split("|")[0]);
        root._applyRecovery(recoveryFile.text());
        root._applyCrash(crashFile.text());
        root._applyStreak(streakFile.text());

        scanProcess.running = true;
        healthyTimer.start();

        if (root.restartedAfterCrash)
            crashToast.start();
    }

    FileView {
        id: recoveryFile

        blockLoading: true
        printErrors: false
        path: `${Paths.state}/shell-recovery`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._applyRecovery(text())
        onLoadFailed: root._applyRecovery("")
    }

    FileView {
        id: crashFile

        blockLoading: true
        printErrors: false
        path: `${Paths.state}/shell-crash`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._applyCrash(text())
        onLoadFailed: root._applyCrash("")
    }

    FileView {
        id: streakFile

        blockLoading: true
        printErrors: false
        path: `${Paths.state}/shell-streak`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._applyStreak(text())
        onLoadFailed: root._applyStreak("")
    }

    FileView {
        id: healthyFile

        blockLoading: true
        printErrors: false
        path: `${Paths.state}/shell-healthy`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.healthyAt = root._number(text().split("|")[0])
        onLoadFailed: root.healthyAt = 0
    }

    FileView {
        id: commitFile

        blockLoading: true
        printErrors: false
        path: `${Quickshell.shellDir}/.current_commit`
        onLoaded: root.commit = text().trim().slice(0, 7)
    }

    Process {
        id: reportProcess

        stdout: StdioCollector { id: reportOut }

        onExited: {
            if (reportOut.text !== "") {
                Quickshell.clipboardText = reportOut.text;
                Toaster.toast(qsTr("Crash report copied"), qsTr("Paste it into the issue you open."), "content_copy");
            }
        }
    }

    Process {
        id: logProcess

        command: ["bash", "-c", "journalctl --user -u caelestia-shell.service -n 200 --no-pager -o cat 2>/dev/null || true"]
        stdout: StdioCollector { id: logOut }

        onExited: {
            if (logOut.text === "")
                return;
            Quickshell.clipboardText = logOut.text;
            Toaster.toast(qsTr("Shell log copied"), qsTr("The last 200 lines are on your clipboard."), "content_copy");
        }
    }

    Process {
        id: helperProcess

        environment: ({ CAELESTIA_SHELL_CONFIG: root.configPath })

        onExited: {
            root.refresh();
            root.changed();
        }
    }

    Process {
        id: scanProcess

        stdout: StdioCollector { id: scanOut }
        stderr: StdioCollector { id: scanErr }
        command: ["bash", "-c", `[ -d "$1" ] || exit 0
find "$1" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\\n' 2>/dev/null | sort -rn | head -n 20`, "_", root.crashesDir]

        onExited: {
            const folders = [];
            for (const line of String(scanOut.text || "").split("\n")) {
                const trimmed = line.trim();
                const space = trimmed.indexOf(" ");
                if (space <= 0)
                    continue;
                folders.push({ time: root._number(trimmed.slice(0, space)), path: trimmed.slice(space + 1) });
            }
            root.crashFolders = folders;
            root.checked = true;
            root._nativeCrashCheck();
        }
    }

    Timer {
        id: healthyTimer

        interval: 5000
        repeat: false
        onTriggered: root.runHelper(["healthy"])
    }

    Timer {
        id: crashToast

        interval: 1500
        repeat: false
        onTriggered: Toaster.toast(qsTr("Caelestia restarted after a crash"), qsTr("It came back on its own. Details are under System → Shell health."), "restart_alt", Toast.Warning)
    }
}
