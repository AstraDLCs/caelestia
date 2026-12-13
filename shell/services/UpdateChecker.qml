pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.services
import "../modules/nexus/common/updateModel.js" as UpdateModel
import "../modules/nexus/common/updateRecords.js" as UpdateRecords
import qs.utils

Singleton {
    id: root

    enum Handoff {
        None,
        Pending,
        Running
    }

    property bool hasUpdate: false
    property string currentBranch: "main"
    property var commits: []
    property var availableBranches: ["main", "dev"]
    property var availableVersions: []
    readonly property string latestTag: root.availableVersions.length > 0 ? root.availableVersions[0] : ""
    readonly property string updateTarget: root.versionSummaryMode ? root.latestTag : (root.commits.length > 0 ? (root.commits[0].fullHash || root.commits[0].hash) : "")
    property int pendingCount: 0
    property bool versionSummaryMode: false
    property string currentVersion: "unknown"
    property string previousVersion: "unknown"
    property string installedCommitHash: ""
    readonly property var installedIdentity: UpdateModel.installedIdentity(root.commits, root.installedCommitHash)
    readonly property var newestIdentity: root.versionSummaryMode ? null : UpdateModel.newestIdentity(root.commits)
    readonly property string installedShort: {
        if (root.installedIdentity !== null && root.installedIdentity !== undefined)
            return root.installedIdentity.short;
        return root.installedCommitHash.substring(0, 7);
    }
    readonly property int loadedCommitCount: root.commits.length
    property string sinceTag: ""
    property int sinceCount: 0
    property var rangeCounts: ({
        total: 0,
        features: 0,
        fixes: 0,
        other: 0
    })

    property bool packagedUpdate: false

    /// What the last finished update recorded, and what a staging run downloaded. The
    /// updater runs in a terminal the shell cannot watch, so a file it writes is the only
    /// account of the outcome that survives the restart the update causes.
    property string lastResultStatus: ""
    property string lastResultLabel: ""
    property string lastResultCode: ""
    property bool lastResultLogout: false
    /// When the updater wrote that result, in epoch milliseconds. Only a fresh one is
    /// announced: the record outlives the restart, so the card in the bar is what a later
    /// login should see rather than the same popup again.
    property double lastResultAtMs: 0
    property string stagedLabel: ""
    /// The notification the timer's last report raised, kept so the next report replaces
    /// it instead of stacking beside it.
    property var noticeNotification: null

    property int progressIndex: 0
    property int progressTotal: 0
    property string progressText: ""
    property double progressAtMs: 0

    readonly property real progressFraction: root.progressTotal > 0 ? Math.min(1, root.progressIndex / root.progressTotal) : 0

    /// How long after it was written a result is still worth a popup. The update restarts
    /// the shell, so this window has to cover a start that arrives just after the record.
    readonly property int resultAnnounceWindowMs: 180000

    /// How old a notice may be and still be worth a popup: the timer writes one and the
    /// shell may be starting behind it.
    readonly property int noticeWindowMs: 600000

    readonly property string stateDir: `${Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"}/caelestia`

    property string _localCommit: ""
    property bool loaded: false
    property bool checkingUpdates: false

    property double lastCheckMs: 0
    property double lastCheckSuccessMs: 0
    property string checkError: ""

    property double latestReleaseMs: 0
    property double deferredUntilMs: 0
    property string deferredTarget: ""
    property string verifyStatus: ""
    property string verifyCheck: ""
    property var logLines: []
    property bool localOffBranch: false

    property int checkIntervalMs: 1800000

    property int devCommitLimit: 10
    property int devCommitOffset: 0
    property bool hasMoreCommits: false
    property bool loadingMoreCommits: false

    property int handoff: UpdateChecker.Handoff.None
    property string handoffVersion: ""
    property double _handoffStartedMs: 0
    property bool _reloadQueued: false

    readonly property int handoffProbeIntervalMs: 2000
    readonly property int handoffGraceMs: 10000
    readonly property bool checkingEnabled: GlobalConfig.general.checkUpdates
    readonly property bool checkFailed: root.checkError !== ""
    readonly property bool everChecked: root.lastCheckSuccessMs > 0

    readonly property string checkHelper: 'H="$(command -v caelestia-check-updates 2>/dev/null || true)"; [ -n "$H" ] || H="$HOME/.local/bin/caelestia-check-updates"; [ -x "$H" ] || { echo "FAIL|The update checker is missing from this install"; exit 1; }; exec "$H" "$@"'

    readonly property bool securityUpdate: {
        const pattern = /cve-\d+|(?:^|[^a-z])security/i;
        const count = root.versionSummaryMode ? Math.min(1, root.commits.length) : Math.min(root.commits.length, root.pendingCount);
        for (let i = 0; i < count; i++) {
            const commit = root.commits[i] || {};
            if (pattern.test(commit.subject || "") || pattern.test(commit.details || ""))
                return true;
        }
        return false;
    }

    /// What the phase model needs to know, gathered where the state lives so a new piece
    /// of it is added here rather than in every surface that describes an update.
    readonly property var flowState: ({
        checking: root.checkingUpdates,
        checkFailed: root.checkFailed,
        hasUpdate: root.hasUpdate,
        versionMode: root.versionSummaryMode,
        latestDateMs: root.latestReleaseMs,
        deferredUntilMs: root.deferredUntilMs,
        deferredTarget: root.deferredTarget,
        staged: root.stagedLabel !== "",
        progressIndex: root.progressIndex,
        progressTotal: root.progressTotal,
        progressAtMs: root.progressAtMs,
        handoff: root.handoff === UpdateChecker.Handoff.Running ? "running" : root.handoff === UpdateChecker.Handoff.Pending ? "pending" : "none",
        resultStatus: root.lastResultStatus,
        resultLogout: root.lastResultLogout,
        verifyStatus: root.verifyStatus,
        security: root.securityUpdate,
        offBranch: root.localOffBranch,
        checkingEnabled: root.checkingEnabled,
        versionKnown: root.currentVersion !== "" && root.currentVersion !== "unknown"
    })

    function clampBranch(branch: string): string {
        return (branch === "dev" || branch === "main") ? branch : "main";
    }

    function updaterArgs(version): list<string> {
        const branch = root.clampBranch(root.currentBranch);
        const ref = version === undefined ? root.handoffVersion : version;
        return ref !== "" ? ["caelestia-update", branch, ref] : ["caelestia-update", branch];
    }

    function stageArgs(version): list<string> {
        const args = root.updaterArgs(version);
        return [args[0], "--stage", ...args.slice(1)];
    }

    function defer(target, untilMs, reason): void {
        Quickshell.execDetached(["sh", "-c",
            'mkdir -p "$1" && printf "%s|%s|%s\\n" "$2" "$3" "$4" > "$1/deferral"',
            "--", root.stateDir, target || "", String(Math.floor((untilMs || 0) / 1000)), reason || ""]);
    }

    /// Putting an update off is always the same offer, so the window is decided here rather
    /// than in each surface that shows the button.
    function deferLater(target): void {
        const what = target === undefined || target === null || target === "" ? root.updateTarget : target;
        root.defer(what, Date.now() + 24 * 60 * 60 * 1000, "later");
    }

    function clearResult(): void {
        root.lastResultStatus = "";
        root.lastResultLabel = "";
        root.lastResultCode = "";
        root.lastResultLogout = false;
        root.lastResultAtMs = 0;
        Quickshell.execDetached(["rm", "-f", `${root.stateDir}/last-update`]);
    }

    /// A record is `status|label|code|logout|time`, written by caelestia-update when it
    /// finished. The time is the fifth field so a record written before it existed still
    /// parses; those results are simply never announced.
    function parseRecord(line): var {
        const parts = line.trim().split("|");
        if (parts.length < 2 || parts[0] === "")
            return null;
        return {
            status: parts[0],
            label: parts[1],
            code: parts.length > 2 ? parts[2] : "",
            logout: parts.length > 3 && parts[3] === "1",
            atMs: parts.length > 4 ? (parseFloat(parts[4]) || 0) * 1000 : 0
        };
    }

    /// The updater used to raise this notification itself, in English, through
    /// notify-send - which only ever reaches the user while this shell is running to
    /// display it, and whose text therefore could not be translated. The shell already
    /// describes the outcome for the bar, so it announces the same words here.
    function announceResult(): void {
        if (root.lastResultStatus === "" || root.lastResultAtMs <= 0)
            return;
        if (Date.now() - root.lastResultAtMs > root.resultAnnounceWindowMs)
            return;

        const card = UpdateStatus.current;
        Notifs.addShellNotification({
            appName: qsTr("Caelestia"),
            summary: card.title,
            body: card.detail,
            materialIcon: card.icon
        });
    }

    /// A notice is `commits|packages|branch|time|version|newest`, written by
    /// caelestia-check-updates when it finds more than it found last time. The version is
    /// the newest release on main, the last field the newest commit's title on any channel;
    /// it is free text, so it is whatever follows the fifth separator.
    function parseNotice(line): var {
        const parts = line.trim().split("|");
        if (parts.length < 4)
            return null;
        return {
            commits: parseInt(parts[0]) || 0,
            packages: parseInt(parts[1]) || 0,
            branch: parts[2] || "",
            atMs: (parseFloat(parts[3]) || 0) * 1000,
            version: parts[4] || "",
            newest: parts.length > 5 ? parts.slice(5).join("|") : ""
        };
    }

    /// Says what the timer found. The timer only counts; the shell is the notification
    /// daemon and the only party that can word the result in the user's language, so it
    /// does, through the same catalogue as the rest of the UI.
    function announcePending(notice): void {
        if (notice === null || (notice.commits === 0 && notice.packages === 0))
            return;
        if (Date.now() - notice.atMs > root.noticeWindowMs)
            return;

        // Each count is its own numerus string so a language can inflect it: "1 commit"
        // and "2 commits" come from the same source.
        const release = notice.branch === "main" && notice.version !== "";
        const commits = qsTr("%n commit(s) on %1", "", notice.commits).arg(notice.branch);
        const packages = qsTr("%n package(s)", "", notice.packages);
        let title;
        let body;
        if (notice.commits > 0 && notice.packages > 0) {
            title = qsTr("Caelestia and system updates");
            body = release ? qsTr("Caelestia %1, %2.").arg(notice.version).arg(packages) : qsTr("%1, %2.").arg(commits).arg(packages);
        } else if (notice.commits > 0 && release) {
            title = qsTr("Caelestia %1 is out").arg(notice.version);
            body = qsTr("Install it from the Updates page.");
        } else if (notice.commits > 0) {
            title = qsTr("Caelestia update");
            body = notice.newest !== "" ? qsTr("%1. Newest: %2").arg(commits).arg(notice.newest) : qsTr("%1.").arg(commits);
        } else {
            title = qsTr("System updates");
            body = qsTr("%1.").arg(packages);
        }

        if (root.noticeNotification)
            root.noticeNotification.close();

        root.noticeNotification = Notifs.addShellNotification({
            appName: qsTr("Caelestia"),
            summary: title,
            body: body,
            materialIcon: "system_update_alt",
            actions: [{
                    identifier: "run",
                    text: qsTr("Install updates"),
                    invoke: () => Quickshell.execDetached([Paths.bin("caelestia"), "shell", "toggleNexus"])
                }]
        });
    }

    // The updater runs in a terminal this shell only spawns, so the lock
    // caelestia-update holds is the only honest answer to "is it running".
    function markHandoff(version): void {
        root.handoffVersion = version === undefined ? "" : version;
        root.handoff = UpdateChecker.Handoff.Pending;
        root._handoffStartedMs = Date.now();
        root.probeHandoff();
    }

    function dismissHandoff(): void {
        root.handoff = UpdateChecker.Handoff.None;
        root.handoffVersion = "";
    }

    function probeHandoff(): void {
        if (handoffProbe.running)
            return;
        handoffProbe.running = true;
    }

    function checkNow(branch): void {
        root.startCheck(branch === undefined ? "" : branch, true);
    }

    function checkInBackground(): void {
        root.startCheck("", false);
    }

    function applyCheck(state): void {
        root.availableBranches = state.branches;
        if (!root.availableBranches.includes(root.currentBranch))
            root.currentBranch = "main";
        root.checkError = state.error;
        root.currentVersion = state.currentVersion;
        root.previousVersion = state.previousVersion;
        root.commits = state.commits;
        root.availableVersions = state.versions;
        root.installedCommitHash = state.installedHash;
        root.sinceTag = state.sinceTag;
        root.sinceCount = state.sinceCount;
        root.rangeCounts = state.rangeCounts;
        root.devCommitOffset = state.commitCount;
        root.hasMoreCommits = state.hasMore;
        root.localOffBranch = state.localOffBranch;
        root.pendingCount = state.pendingCount;
        root.hasUpdate = state.hasUpdate;
        root.latestReleaseMs = state.latestMs;
        root.versionSummaryMode = state.versionMode;
    }

    function startCheck(branch, manual) {
        // Only an automatic check honours the periodic-check setting: a user who
        // presses Check must get an answer even with checking switched off,
        // otherwise the setting turns the whole page into a dead end.
        if (!manual && !root.checkingEnabled)
            return;
        // Only an explicit branch pick re-points the tracked update channel;
        // background checks must not fight the channel the updater recorded from
        // the tree it actually installed (issue #565).
        root.currentBranch = root.clampBranch(branch === "" ? root.currentBranch : branch);
        checkingUpdates = true;
        checkError = "";
        devCommitOffset = 0;
        hasMoreCommits = false;
        checkClaudeCodeUpdate();

        const args = ["--records", "--branch", root.currentBranch, "--limit", String(root.devCommitLimit)];
        if (branch !== "")
            args.push("--persist");
        gitProcess.command = ["sh", "-c", root.checkHelper, "--", ...args];
        gitProcess.running = true;
    }

    function reload() {
        loaded = false;
        if (localCommitProcess.running) {
            root._reloadQueued = true;
            return;
        }
        localCommitProcess.running = true;
    }

    function loadMoreCommits(): void {
        if (root.loadingMoreCommits || !root.hasMoreCommits || root.currentBranch !== "dev")
            return;
        root.loadingMoreCommits = true;
        moreCommitsProcess.command = ["sh", "-c", root.checkHelper, "--",
            "--records", "--branch", root.currentBranch,
            "--skip", String(root.devCommitOffset), "--limit", String(root.devCommitLimit), "--more"];
        moreCommitsProcess.running = true;
    }

    Component.onCompleted: {
        localCommitProcess.running = true;
        root.probeHandoff();
    }

    Process {
        id: localCommitProcess

        command: ["sh", "-c", root.checkHelper, "--", "--state"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split("|");
                root._localCommit = parts[0];
                if (parts.length > 1 && parts[1] !== "")
                    root.currentBranch = parts[1];
                if (parts.length > 2)
                    root.packagedUpdate = parts[2] === "1";
                if (parts.length > 3 && parts[3] !== "")
                    root.currentVersion = parts[3];
                root.loaded = true;
                verifyProcess.running = true;
                root.checkInBackground();
            }
        }
        onExited: {
            if (root._reloadQueued) {
                root._reloadQueued = false;
                localCommitProcess.running = true;
            }
        }
    }

    Process {
        id: verifyProcess

        command: ["sh", "-c", 'H="$(command -v caelestia-verify-install 2>/dev/null || true)"; [ -n "$H" ] || H="$HOME/.local/bin/caelestia-verify-install"; [ -x "$H" ] && exec "$H"']
    }

    Process {
        id: gitProcess

        command: []
        onExited: code => {
            root.checkingUpdates = false;
            root.lastCheckMs = Date.now();
            if (root.checkError === "" && code !== 0)
                root.checkError = qsTr("The update check failed");
            if (root.checkError === "")
                root.lastCheckSuccessMs = Date.now();
        }

        stdout: StdioCollector {
            onStreamFinished: root.applyCheck(UpdateRecords.parse(text))
        }
    }

    Process {
        id: moreCommitsProcess

        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                const page = UpdateRecords.parseMore(text);
                const seen = new Set();
                for (let i = 0; i < root.commits.length; i++)
                    seen.add(root.commits[i].fullHash || (root.commits[i].hash + "|" + root.commits[i].subject));
                const fresh = page.commits.filter(commit => {
                    const key = commit.fullHash || (commit.hash + "|" + commit.subject);
                    if (seen.has(key))
                        return false;
                    seen.add(key);
                    return true;
                });
                root.devCommitOffset += page.commitCount;
                root.hasMoreCommits = page.hasMore;
                root.commits = root.commits.concat(fresh);
            }
        }
        onExited: _code => {
            root.loadingMoreCommits = false;
        }
    }
    property string claudeCodeVersion: ""

    property string claudeCodeLatestVersion: ""

    property bool claudeCodeChecking: false

    readonly property bool claudeCodeInstalled: claudeCodeVersion !== ""

    readonly property bool claudeCodeHasUpdate: claudeCodeInstalled
        && claudeCodeLatestVersion !== ""
        && claudeCodeLatestVersion !== claudeCodeVersion

    function checkClaudeCodeUpdate(): void {
        if (!GlobalConfig.ai.enableClaudeCode)
            return;
        claudeCodeChecking = true;
        claudeCodeProcess.running = false;
        claudeCodeProcess.running = true;
    }

    Process {
        id: claudeCodeProcess

        command: ["sh", "-c", `
BIN="$HOME/.local/bin/claude"
INSTALLED=""
[ -x "$BIN" ] && INSTALLED="$("$BIN" --version 2>/dev/null | grep -oE '[0-9]+\\.[0-9]+\\.[0-9]+' | head -1)"
LATEST="$(curl -fsSL --max-time 10 https://downloads.claude.ai/claude-code-releases/latest 2>/dev/null | head -1)"
case "$LATEST" in [0-9]*) ;; *) LATEST="" ;; esac
echo "$INSTALLED|$LATEST"
`]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = (text || "").trim().split("|");
                root.claudeCodeVersion = (parts[0] || "").trim();
                root.claudeCodeLatestVersion = (parts[1] || "").trim();
                root.claudeCodeChecking = false;
            }
        }
        onExited: root.claudeCodeChecking = false
    }

    Process {
        id: handoffProbe

        command: ["bash", "-c", `
LOCK="\${XDG_RUNTIME_DIR:-\${TMPDIR:-/tmp}}/caelestia-$UID/update.lock"
[ -e "$LOCK" ] || exit 0
command -v flock >/dev/null 2>&1 || exit 0
flock -n "$LOCK" true 2>/dev/null && exit 0
exit 1
`]
        onExited: code => {
            if (code === 1) {
                root.handoff = UpdateChecker.Handoff.Running;
                return;
            }
            if (root.handoff === UpdateChecker.Handoff.None)
                return;
            if (root.handoff === UpdateChecker.Handoff.Pending && Date.now() - root._handoffStartedMs <= root.handoffGraceMs)
                return;
            root.dismissHandoff();
            root.checkInBackground();
        }
    }

    Timer {
        interval: root.handoffProbeIntervalMs
        repeat: true
        running: root.handoff !== UpdateChecker.Handoff.None
        onTriggered: root.probeHandoff()
    }

    FileView {
        path: `${Quickshell.env("HOME")}/.config/quickshell/caelestia/.current_commit`
        watchChanges: true
        printErrors: false
        onFileChanged: root.reload()
    }

    // The account of the last run, written by caelestia-update as its final act. Read on
    // start because the update restarts the shell, which is the only moment it is news.
    FileView {
        id: resultFile

        path: `${root.stateDir}/last-update`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const record = root.parseRecord(text());
            root.lastResultStatus = record === null ? "" : record.status;
            root.lastResultLabel = record === null ? "" : record.label;
            root.lastResultCode = record === null ? "" : record.code;
            root.lastResultLogout = record !== null && record.logout;
            if (root.lastResultLogout)
                loggedInSinceProcess.running = true;
            root.lastResultAtMs = record === null ? 0 : record.atMs;
            root.announceResult();
        }
        onLoadFailed: {
            root.lastResultStatus = "";
            root.lastResultLabel = "";
            root.lastResultCode = "";
            root.lastResultLogout = false;
            root.lastResultAtMs = 0;
        }
    }

    Process {
        id: loggedInSinceProcess

        command: ["sh", Quickshell.shellPath("scripts/logged_in_since.sh"), `${root.stateDir}/last-update`]
        onExited: code => {
            if (code === 0)
                root.lastResultLogout = false;
        }
    }

    FileView {
        id: stagedFile

        path: `${root.stateDir}/staged-update`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const record = root.parseRecord(text());
            root.stagedLabel = record === null ? "" : record.label;
        }
        onLoadFailed: root.stagedLabel = ""
    }

    FileView {
        id: progressFile

        path: `${root.stateDir}/progress`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const parts = text().trim().split("|");
            if (parts.length < 4) {
                root.progressTotal = 0;
                return;
            }
            root.progressIndex = parseInt(parts[0]) || 0;
            root.progressTotal = parseInt(parts[1]) || 0;
            root.progressText = parts[2] || "";
            root.progressAtMs = (parseFloat(parts[3]) || 0) * 1000;
        }
        onLoadFailed: root.progressTotal = 0
    }

    FileView {
        id: deferralFile

        path: `${root.stateDir}/deferral`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const parts = text().trim().split("|");
            root.deferredTarget = parts[0] || "";
            root.deferredUntilMs = (parseFloat(parts[1]) || 0) * 1000;
        }
        onLoadFailed: {
            root.deferredTarget = "";
            root.deferredUntilMs = 0;
        }
    }

    FileView {
        id: verifyFile

        path: `${root.stateDir}/verify`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const parts = text().trim().split("|");
            root.verifyStatus = parts[0] || "";
            root.verifyCheck = parts[1] || "";
        }
        onLoadFailed: {
            root.verifyStatus = "";
            root.verifyCheck = "";
        }
    }

    FileView {
        id: logFile

        path: `${root.stateDir}/update-log`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const lines = text().trim().split("\n").filter(line => line !== "");
            root.logLines = lines.slice(-10).reverse();
        }
        onLoadFailed: root.logLines = []
    }

    // The timer's one shot. It says what it found and the shell says it out loud, then
    // removes the file: a notice is news once, not an item to repeat at every login.
    FileView {
        id: noticeFile

        path: `${root.stateDir}/update-notice`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.announcePending(root.parseNotice(text()));
            Quickshell.execDetached(["rm", "-f", `${root.stateDir}/update-notice`]);
        }
    }

    Timer {
        id: autoCheckTimer

        interval: root.checkIntervalMs
        repeat: true
        running: GlobalConfig.general.checkUpdates && root.loaded
        onTriggered: {
            if (!root.checkingUpdates)
                root.checkInBackground();
        }
    }
}
