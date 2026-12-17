pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.services
import qs.utils

// The shell's half of the health ledger. The record itself belongs to
// shell/scripts/shell-health.sh - the autostart wrapper writes the attempts, the unit's
// ExecStopPost writes the outcomes - and this service reads the files back, marks the start
// healthy once the shell is up, and turns the record into the words the recovery notice and
// the health page both show.
Singleton {
    id: root

    readonly property string helper: Quickshell.shellPath("scripts/shell-health.sh")
    readonly property string doctorScript: Quickshell.shellPath("scripts/shell-doctor.py")
    readonly property string configPath: Quickshell.shellPath("shell.qml")
    readonly property string configFile: `${Paths.config}/shell.json`
    readonly property string doctorLivePath: `${Paths.state}/doctor-live.json`

    // What the last doctor scan said: the schema-1 report shell-doctor.py printed, or null.
    property var doctor: null
    property bool doctorRunning: false
    property string doctorError: ""
    property double doctorAt: 0
    property var _doctorNextArgs: null
    // The doctor scan to run once the pending helper write has landed, or null.
    property var _doctorAfterHelper: null
    // The check or group currently being fixed, the id whose result is pending, and the
    // last result so a failed fix can say why without replacing the report.
    property string fixingId: ""
    property bool fixingAll: false
    property string _activeFix: ""
    property var fixOutcome: null
    property bool _liveReady: false

    // What the launcher had to change for this start: null, or { kind, detail, epoch, ack }.
    property var recovery: null
    // The last run that died: null, or { epoch, result, status, detail }.
    property var crash: null
    // Crash folders the Quickshell crash reporter left, newest first: [{ time, path }].
    property var crashFolders: []
    // Consecutive starts that never became healthy, and when the first of them was.
    property int streak: 0
    property double streakFirst: 0
    // When the shell was last marked healthy, as the ledger has it. At startup this is the
    // mark the previous run left: this run only writes its own once it is up.
    property double healthyAt: 0
    // The startup scan of the crash folders has finished, so the notice knows everything it
    // is going to say before it is built.
    property bool scanned: false
    property bool _loopHandled: false
    // Helper commands waiting for the one before them to finish.
    property var _pending: []

    // The installed build, for the record and the report.
    property string commit: ""

    // The crash handler relaunches the shell in place, so nothing counts those deaths: this
    // many crash folders inside this window are a crash loop.
    readonly property int crashLoopCount: 2
    readonly property int crashLoopWindowSeconds: 900

    readonly property string issueUrl: "https://github.com/caelestia-kde/caelestia/issues/new?template=crash.yml"
    readonly property var lastCrashFolder: root.crashFolders.length > 0 ? root.crashFolders[0] : null

    readonly property bool safeMode: PluginLoader.safeMode
    readonly property bool needsRecoveryWindow: root.recovery !== null && !root.recovery.ack

    // The recovery record in words. The notice and the health page both show these, so the
    // two cannot describe the same recovery differently.
    readonly property string recoveryTitle: {
        switch (root.recovery === null ? "" : root.recovery.kind) {
        case "rolled-back":
            return qsTr("Caelestia rolled back the update");
        case "native-crash":
            return qsTr("Caelestia restarted without plugins after crashing %1 times").arg(root.crashLoopCount);
        case "safe-mode":
            return qsTr("Caelestia needed safe mode");
        default:
            return "";
        }
    }

    readonly property string recoveryDetail: {
        switch (root.recovery === null ? "" : root.recovery.kind) {
        case "rolled-back":
            return root.recovery.detail === ""
                ? qsTr("The new build did not start, so the previous one was put back. Nothing you had was deleted.")
                : qsTr("The new build did not start, so the previous one (%1) was put back. Nothing you had was deleted.").arg(root.recovery.detail);
        case "native-crash":
            return qsTr("The shell crashed %1 times in a row, so it was started with plugins turned off. Nothing was deleted and your settings are unchanged.").arg(root.crashLoopCount);
        case "safe-mode":
            return qsTr("The shell failed to start 3 times in a row, so it was started with plugins turned off. Nothing was deleted and your settings are unchanged.");
        default:
            return "";
        }
    }

    // The crash record in words. The shell script names signals for the terminal and the
    // report; this is the same naming for the page.
    readonly property string crashText: {
        if (root.crash === null)
            return "";
        if (root.crash.result === "timeout")
            return qsTr("timed out");
        if (root.crash.result !== "signal")
            return qsTr("exited with status %1").arg(root.crash.status);
        switch (Number(root.crash.status)) {
        case 4:
            return qsTr("illegal instruction (SIGILL)");
        case 6:
            return qsTr("aborted (SIGABRT)");
        case 7:
            return qsTr("bus error (SIGBUS)");
        case 8:
            return qsTr("floating point error (SIGFPE)");
        case 11:
            return qsTr("segmentation fault (SIGSEGV)");
        default:
            return qsTr("killed by signal %1").arg(root.crash.status);
        }
    }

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
        // lastEnabledAt is a millisecond clock; the ledger counts seconds.
        return PluginLoader.lastEnabledAt >= since * 1000 - 86400000 ? plugin : null;
    }

    // A shell that was working and then died: the unit restarted it, nothing was taken
    // away, and the only thing to say is that it happened once.
    readonly property bool restartedAfterCrash: {
        if (root.healthyAt <= 0 || root.crash === null || root.safeMode)
            return false;
        if (root.crash.epoch <= root.healthyAt)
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

    function _plain(value): string {
        return String(value ?? "").replace(/\x1b\[[0-9;]*[A-Za-z]/g, "").trim();
    }

    function parseCrash(text): var {
        const parts = String(text || "").trim().split("|");
        if (parts.length < 3 || parts[0] === "")
            return null;
        return {
            epoch: root._number(parts[0]),
            result: parts[1],
            status: parts[2],
            detail: root._plain(parts.slice(3).join("|"))
        };
    }

    function _number(value): double {
        const parsed = Number(value);
        return isFinite(parsed) ? parsed : 0;
    }

    function _applyRecovery(text): void {
        const next = root.parseRecovery(text);
        if (JSON.stringify(next) === JSON.stringify(root.recovery))
            return;
        root.recovery = next;
        root.changed();
    }

    function _applyCrash(text): void {
        const next = root.parseCrash(text);
        if (JSON.stringify(next) === JSON.stringify(root.crash))
            return;
        root.crash = next;
        root.changed();
    }

    function _applyStreak(text): void {
        const parts = String(text || "").trim().split("|");
        root.streak = root._number(parts[0]);
        root.streakFirst = root._number(parts[1]);
    }

    function refresh(): void {
        recoveryFile.reload();
        crashFile.reload();
        streakFile.reload();
        healthyFile.reload();
    }

    // The state transitions are quick writes to the same handful of files, so they run one
    // at a time. A call that arrives while another runs waits for it instead of being
    // dropped: a dropped `ack` would bring the notice back on the next start, and a dropped
    // `healthy` would count this start as one that never got up.
    function runHelper(args): void {
        root._pending = root._pending.concat([args]);
        root._runPending();
    }

    function _runPending(): void {
        if (helperProcess.running || root._pending.length === 0)
            return;
        helperProcess.command = ["bash", root.helper].concat(root._pending[0]);
        root._pending = root._pending.slice(1);
        helperProcess.running = true;
    }

    function acknowledge(): void {
        // Marked read here as well as on disk, so the notice cannot reopen in the gap before
        // the helper's write lands.
        if (root.recovery !== null)
            root.recovery = Object.assign({}, root.recovery, { ack: true });
        root.runHelper(["ack"]);
        root._doctorAfterHelper = [];
    }

    // What only the running shell knows: the options the config could not read and the
    // plugins that failed to load. The doctor reads this from --live or from the file the
    // service keeps beside the health ledger, so a terminal run sees the same facts.
    function _configDiagnostics(): var {
        const out = [];
        const items = GlobalConfig.diagnostics;
        for (let i = 0; i < items.length; i++) {
            const item = items[i];
            out.push({ option: String(item.option ?? ""), message: String(item.message ?? "") });
        }
        return out;
    }

    function _livePluginErrors(): var {
        const out = {};
        const errors = PluginLoader.loadErrors || {};
        for (const key in errors) {
            const plugin = PluginLoader.pluginById(key);
            if (plugin !== null && !plugin.enabled)
                continue;
            out[key] = errors[key];
        }
        return out;
    }

    function _liveFactsJson(): string {
        const suspect = root.suspect;
        return JSON.stringify({
            schema: 1,
            writtenAt: Date.now() / 1000,
            safeMode: PluginLoader.safeMode,
            enabledCount: PluginLoader.enabledCount,
            loadedCount: PluginLoader.loadedCount,
            pluginLoadErrors: root._livePluginErrors(),
            configDiagnostics: root._configDiagnostics(),
            suspect: suspect === null ? null : { id: suspect.id || suspect.name, name: suspect.name }
        });
    }

    // Runs the doctor in the background. A request that arrives during a scan is queued so a
    // fix clicked mid-scan is not lost, the same way the helper commands queue above.
    function runDoctor(args): void {
        if (doctorProcess.running) {
            root._doctorNextArgs = args || [];
            return;
        }
        if (root._activeFix === "")
            root.fixOutcome = null;
        const facts = root._liveFactsJson();
        doctorLiveFile.setText(facts);
        root.doctorError = "";
        root.doctorRunning = true;
        doctorProcess.environment = {
            CAELESTIA_DOCTOR_LIVE: facts,
            CAELESTIA_SHELL_CONFIG: root.configPath
        };
        doctorProcess.command = ["python3", root.doctorScript, "--json"].concat(args || []);
        doctorProcess.running = true;
    }

    function _isDisruptiveAction(action): bool {
        return action === "safe_mode_on" || action === "safe_mode_off" || action === "restart_shell"
            || action === "start_shell" || action === "ack_recovery" || action === "clear_record";
    }

    function isSafeFix(fix): bool {
        return fix !== null && fix !== undefined && (fix.kind === "explicit" || fix.kind === "auto")
            && String(fix.action ?? "") !== "" && !root._isDisruptiveAction(fix.action);
    }

    function safeFixIds(): var {
        const checks = root.doctor !== null && root.doctor !== undefined && root.doctor.checks
            ? root.doctor.checks
            : [];
        const ids = [];
        for (let i = 0; i < checks.length; i++) {
            const check = checks[i];
            if ((check.status === "error" || check.status === "warning") && root.isSafeFix(check.fix))
                ids.push(check.id);
        }
        return ids;
    }

    function fixCheck(id): bool {
        if (root.doctorRunning)
            return false;
        root.fixingId = id;
        root.fixingAll = false;
        root._activeFix = id;
        root.fixOutcome = null;
        root.runDoctor(["--fix", id]);
        return true;
    }

    function fixAllSafe(): bool {
        if (root.doctorRunning)
            return false;
        const ids = root.safeFixIds();
        if (ids.length === 0)
            return false;
        root.fixingId = "";
        root.fixingAll = true;
        root._activeFix = "__all__";
        root.fixOutcome = null;
        root.runDoctor(["--fix"].concat(ids));
        return true;
    }

    function openFixTarget(fix): bool {
        if (fix === null || fix === undefined)
            return false;
        const target = String(fix.uiTarget ?? "") || String(fix.target ?? "");
        switch (fix.ui) {
        case "open_config":
            Launch.exec(["xdg-open", target || root.configFile]);
            return true;
        case "open_folder":
            if (target !== "")
                Launch.exec(["xdg-open", target]);
            return target !== "";
        case "open_page":
            return false;
        case "open_log":
            if (Launch.terminalAvailable) {
                Launch.runHeldInTerminal(["journalctl", "--user", "-u", target || "caelestia-shell.service", "-n", "200", "--no-pager"]);
                return true;
            }
            root.copyLog();
            return true;
        default:
            return false;
        }
    }

    function refreshDoctor(): void {
        root.runDoctor([]);
    }

    function _syncLiveFacts(): void {
        if (!root._liveReady)
            return;
        root.doctorLiveFile.setText(root._liveFactsJson());
    }

    function turnPluginsBackOn(): void {
        Launch.exec([Paths.bin("caelestia"), "safe-mode", "off"]);
    }

    function clearRecord(): void {
        root.runHelper(["clear"]);
        root._doctorAfterHelper = [];
    }

    function copyLog(): void {
        if (logProcess.running)
            return;
        logProcess.running = true;
    }

    // The report is built by scripts/crash-report.sh, which the CLI uses too, and copied to
    // the clipboard: nothing is sent anywhere by the shell itself, and the issue template is
    // what the pasted text goes into. What only the running shell knows - the options the
    // config could not read, the plugins that failed - is handed to it as it prints.
    function copyReport(): void {
        if (reportProcess.running)
            return;
        const configIssues = GlobalConfig.diagnostics.length;
        const failures = Object.keys(PluginLoader.loadErrors);
        reportProcess.environment = {
            CAELESTIA_SHELL_CONFIG: root.configPath,
            CAELESTIA_REPORT_CONFIG_ISSUES: configIssues === 0 ? "none" : String(configIssues),
            CAELESTIA_REPORT_PLUGIN_FAILURES: failures.length === 0 ? "none" : failures.join(", "),
            CAELESTIA_DOCTOR_LIVE: root._liveFactsJson()
        };
        reportProcess.command = ["bash", Quickshell.shellPath("scripts/crash-report.sh")];
        reportProcess.running = true;
    }

    function openIssue(): void {
        Qt.openUrlExternally(root.issueUrl);
    }

    // The Quickshell crash reporter relaunches the shell itself after a signal crash, so
    // neither the wrapper's ladder nor the unit's ExecStopPost sees those deaths. The crash
    // folders are the only trace left, and a run of them is a loop: the shell leaves plugins
    // out for itself rather than crash again.
    function _checkCrashLoop(): void {
        if (root._loopHandled || root.safeMode)
            return;
        const cutoff = Date.now() / 1000 - root.crashLoopWindowSeconds;
        var recent = 0;
        for (const folder of root.crashFolders) {
            if (folder.time >= cutoff)
                recent++;
        }
        if (recent < root.crashLoopCount)
            return;
        root._loopHandled = true;
        root.runHelper(["native-loop"]);
        PluginLoader.enterSafeMode();
    }

    Component.onCompleted: {
        root._liveReady = true;
        root._syncLiveFacts();
        // The healthy mark on disk still belongs to the previous run: this one writes its own
        // five seconds in. Reading the records here is what tells a restart of a working
        // shell from a start that never got up.
        root.healthyAt = root._number(healthyFile.text().split("|")[0]);
        root._applyRecovery(recoveryFile.text());
        root._applyCrash(crashFile.text());
        root._applyStreak(streakFile.text());

        scanProcess.running = true;
        healthyTimer.start();

        if (root.restartedAfterCrash)
            crashToast.start();
        if (root.safeMode && !root.needsRecoveryWindow)
            safeModeToast.start();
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
        // Where the updater records what it installed, the same file UpdateChecker reads: a
        // packaged install keeps its shell config in /etc, but not the revision it is running.
        path: `${Quickshell.env("HOME")}/.config/quickshell/caelestia/.current_commit`
        onLoaded: root.commit = text().trim().slice(0, 7)
    }

    FileView {
        id: doctorLiveFile

        printErrors: false
        path: root.doctorLivePath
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
            root._runPending();
            if (root._doctorAfterHelper !== null && root._pending.length === 0 && !helperProcess.running) {
                const args = root._doctorAfterHelper;
                root._doctorAfterHelper = null;
                root.runDoctor(args);
            }
        }
    }

    Process {
        id: scanProcess

        command: ["bash", root.helper, "crashes"]
        stdout: StdioCollector { id: scanOut }

        onExited: {
            const folders = [];
            for (const line of String(scanOut.text || "").split("\n")) {
                const parts = line.trim().split("|");
                if (parts.length < 2 || parts[1] === "")
                    continue;
                folders.push({ time: root._number(parts[0]), path: parts.slice(1).join("|") });
            }
            root.crashFolders = folders;
            root.scanned = true;
            root._checkCrashLoop();
            root.changed();
        }
    }

    Process {
        id: doctorProcess

        stderr: StdioCollector { id: doctorErr }
        stdout: StdioCollector { id: doctorOut }

        onExited: code => {
            root.doctorRunning = false;
            const activeFix = root._activeFix;
            root._activeFix = "";
            root.fixingId = "";
            root.fixingAll = false;
            const raw = String(doctorOut.text || "").trim();
            let parsed = null;
            if (raw !== "") {
                try {
                    parsed = JSON.parse(raw);
                } catch (error) {
                    parsed = null;
                }
            }
            if (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed)) {
                root.doctor = parsed;
                root.doctorAt = Date.now();
                root.doctorError = "";
            } else {
                root.doctorError = String(doctorErr.text || "").trim() || qsTr("The health check did not finish (exit %1).").arg(code);
            }
            if (activeFix !== "") {
                if (activeFix === "__all__") {
                    const fixed = parsed !== null && parsed.summary ? root._number(parsed.summary.fixed) : 0;
                    root.fixOutcome = { id: activeFix, ok: fixed > 0, message: "" };
                    if (fixed > 0)
                        Toaster.toast(qsTr("Issues fixed"), qsTr("%1 checks were resolved.").arg(fixed), "check_circle");
                } else if (parsed !== null && parsed.checks) {
                    let check = null;
                    for (const item of parsed.checks) {
                        if (item.id === activeFix) {
                            check = item;
                            break;
                        }
                    }
                    const ok = check !== null && check.fixed === true;
                    root.fixOutcome = {
                        id: activeFix,
                        ok: ok,
                        message: ok ? "" : (check !== null ? (check.detail || check.title) : root.doctorError)
                    };
                    if (ok) {
                        Toaster.toast(qsTr("Issue fixed"), qsTr("The check passed after the fix."), "check_circle");
                    }
                } else {
                    root.fixOutcome = { id: activeFix, ok: false, message: root.doctorError };
                }
            }
            root.changed();
            if (root._doctorNextArgs !== null) {
                const next = root._doctorNextArgs;
                root._doctorNextArgs = null;
                root.runDoctor(next);
            }
        }
    }

    Connections {
        function onDiagnosticsChanged(): void {
            root._syncLiveFacts();
        }

        target: GlobalConfig
    }

    Connections {
        function onLoadErrorsChanged(): void {
            root._syncLiveFacts();
        }

        target: PluginLoader
    }

    IpcHandler {
        function acknowledge(): void {
            root.acknowledge();
        }

        function disablePlugin(id: string): bool {
            const plugin = PluginLoader.pluginById(id);
            if (plugin === null)
                return false;
            PluginLoader.setPluginEnabled(plugin.id || plugin.name, false);
            doctorLiveFile.setText(root._liveFactsJson());
            return true;
        }

        function recheck(): void {
            root.runDoctor([]);
        }

        target: "shellHealth"
    }

    Timer {
        id: healthyTimer

        interval: 5000
        repeat: false
        onTriggered: {
            root.runHelper(["healthy"]);
            // The safe auto-fixes run once the start has been marked healthy. The script
            // decides which fixes qualify and skips them in safe mode or when opted out.
            root._doctorAfterHelper = ["--auto-fix"];
        }
    }

    Timer {
        id: safeModeToast

        interval: 1500
        repeat: false
        onTriggered: Toaster.toast(qsTr("Safe mode is on"), qsTr("Plugins are paused. Open System → Shell health to turn them back on."), "shield", Toast.Warning)
    }

    Timer {
        id: crashToast

        interval: 1500
        repeat: false
        onTriggered: Toaster.toast(qsTr("Caelestia restarted after a crash"), qsTr("It came back on its own. Details are under System → Shell health."), "restart_alt", Toast.Warning)
    }
}
