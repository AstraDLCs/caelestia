pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtCore
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common
import "../common/updateModel.js" as UpdateModel

PageBase {
    id: root

    readonly property list<MenuItem> branchItems: branchVariants.instances

    readonly property var activeBranchItem: {
        const found = branchItems.find(function(i) {
            return i.text === UpdateChecker.currentBranch;
        });
        return found || (branchItems.length > 0 ? branchItems[0] : null);
    }

    property string selectedVersionId: ""
    property string pendingBranch: ""
    property bool launchFailed: false
    property bool awaitingStart: false
    property string backupError: ""
    property bool historyExpanded: false
    property bool historyHousekeeping: false
    property bool detailsExpanded: false

    readonly property bool branchDataLoading: root.pendingBranch !== "" && UpdateChecker.checkingUpdates

    readonly property var entries: UpdateModel.deriveEntries({
        versionSummaryMode: UpdateChecker.versionSummaryMode,
        availableVersions: UpdateChecker.availableVersions,
        currentVersion: UpdateChecker.currentVersion,
        commits: UpdateChecker.commits,
        installedCommitHash: UpdateChecker.installedCommitHash,
        offBranch: UpdateChecker.localOffBranch
    })

    readonly property var selection: UpdateModel.entryById(root.entries, root.selectedVersionId)

    readonly property var status: UpdateStatus.describe(root.selection, root.launchFailed)

    readonly property var preview: UpdateModel.previewEntry(root.entries, root.selectedVersionId)
    readonly property string notesText: root.preview !== null && root.preview.isRelease ? UpdateModel.formatNotes(root.preview.details) : ""
    readonly property string releaseUrl: root.preview !== null && root.preview.isRelease ? root.preview.url : ""

    readonly property string backupDir: UpdateChecker.packagedUpdate ? "~/.cache/caelestia-kde/backups" : "~/.config/caelestia-update/backups"
    property string lastBackup: ""

    readonly property var holdItem: {
        const items = holdVariants.instances;
        for (let i = 0; i < items.length; i++) {
            if (items[i].value === GlobalConfig.general.updates.holdDays)
                return items[i];
        }
        return items.length > 0 ? items[0] : null;
    }

    readonly property string undoText: {
        if (root.lastBackup === "")
            return qsTr("None yet");
        const match = /^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})$/.exec(root.lastBackup);
        if (match === null)
            return root.lastBackup;
        const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]), Number(match[4]), Number(match[5]), Number(match[6]));
        return date.toLocaleString(Qt.locale(), Locale.ShortFormat);
    }
    readonly property string targetText: {
        const target = UpdateChecker.updateTarget;
        if (target === "")
            return UpdateChecker.currentBranch;
        return /^[0-9a-f]{7,40}$/.test(target) ? target.substring(0, 8) : target;
    }
    readonly property string verifyText: UpdateChecker.verifyStatus === "ok" ? qsTr("The last install checked out") : UpdateChecker.verifyStatus === "failed" ? qsTr("Failed: %1").arg(UpdateChecker.verifyCheck) : qsTr("Not checked since an install")

    readonly property int inset: Tokens.padding.largeIncreased

    readonly property var actions: ({
        check: () => root.checkNow(),
        turnOn: () => {
            GlobalConfig.general.checkUpdates = true;
            root.checkNow();
        },
        restore: () => confirmDialog.open(),
        install: () => root.launchUpdater(),
        reinstall: () => root.launchUpdater(),
        terminal: () => root.runInTerminal(),
        stage: () => root.stageUpdate(),
        copy: () => root.copyCommand(),
        defer: () => root.deferUpdate(),
        details: () => root.scrollToDetails(),
        logout: () => root.logOut(),
        restart: () => root.restartShell(),
        clear: () => root.selectedVersionId = "",
        dismissResult: () => UpdateChecker.clearResult()
    })

    function runAction(key): void {
        const action = root.actions[key];
        if (action !== undefined)
            action();
    }
    function checkNow(): void {
        root.launchFailed = false;
        UpdateChecker.checkNow();
    }

    function scrollToTop(): void {
        root.flickable.contentY = 0;
    }

    function scrollTo(y): void {
        const max = Math.max(0, root.flickable.contentHeight - root.flickable.height);
        root.flickable.contentY = Math.max(0, Math.min(max, y));
    }

    function scrollToDetails(): void {
        root.detailsExpanded = true;
        Qt.callLater(function() {
            root.scrollTo(detailsSection.mapToItem(root.flickable.contentItem, 0, 0).y - Tokens.padding.large);
        });
    }

    function scrollToHero(): void {
        root.scrollTo(0);
    }

    function maybeLoadMore(): void {
        if (!root.historyExpanded)
            return;
        const wanted = Math.min(UpdateChecker.pendingCount, 50);
        if (wanted <= 0 || UpdateChecker.loadedCommitCount >= wanted)
            return;
        if (!UpdateChecker.hasMoreCommits || UpdateChecker.loadingMoreCommits)
            return;
        UpdateChecker.loadMoreCommits();
    }

    function selectEntry(entryId): void {
        const entry = UpdateModel.entryById(root.entries, entryId);
        if (entry === null)
            return;
        root.selectedVersionId = entryId;
        root.scrollToHero();
    }

    function deferUpdate(): void {
        UpdateChecker.deferLater(root.selection !== null ? root.selection.id : undefined);
    }

    function copyCommand(): void {
        const version = root.selectedVersionId === "" ? undefined : root.selectedVersionId;
        const command = UpdateChecker.updaterArgs(version).join(" ");
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "--", command]);
    }

    function launchInTerminal(args): void {
        if (!Launch.terminalAvailable) {
            root.launchFailed = true;
            return;
        }
        Launch.runHeldInTerminal(args);
    }

    function launchUpdater(): void {
        root.launchFailed = false;
        const version = root.selectedVersionId !== ""
            ? root.selectedVersionId
            : UpdateChecker.versionSummaryMode && UpdateChecker.latestTag !== ""
                ? UpdateChecker.latestTag
                : UpdateChecker.handoffVersion;
        root.selectedVersionId = "";
        Launch.exec(UpdateChecker.updaterArgs(version));
        UpdateChecker.markHandoff(version);
        root.awaitingStart = true;
    }

    function runInTerminal(): void {
        root.launchFailed = false;
        const version = UpdateChecker.handoffVersion;
        root.launchInTerminal(UpdateChecker.updaterArgs(version));
        UpdateChecker.markHandoff(version);
    }

    function stageUpdate(): void {
        root.launchFailed = false;
        const version = root.selectedVersionId === "" ? undefined : root.selectedVersionId;
        root.launchInTerminal(UpdateChecker.stageArgs(version));
    }

    function logOut(): void {
        Launch.exec(["sh", "-c", "if command -v qdbus6 >/dev/null 2>&1; then exec qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout; elif command -v qdbus >/dev/null 2>&1; then exec qdbus org.kde.Shutdown /Shutdown org.kde.Shutdown.logout; fi"]);
    }

    function restartShell(): void {
        Launch.exec(["bash", Paths.absolutePath("~/.config/quickshell/caelestia/scripts/restart_shell.sh")]);
    }

    title: qsTr("Updates")

    Component.onCompleted: root.scrollToTop()

    onVisibleChanged: {
        if (root.visible)
            root.scrollToTop();
    }

    Item {
        visible: false

        Timer {
            interval: 20000
            repeat: false
            running: root.awaitingStart && UpdateChecker.handoff === UpdateChecker.Handoff.Pending && UpdateChecker.progressTotal === 0
            onTriggered: {
                root.awaitingStart = false;
                root.launchFailed = true;
            }
        }

        Connections {
            function onProgressTotalChanged(): void {
                if (UpdateChecker.progressTotal === 0)
                    return;
                root.awaitingStart = false;
                root.launchFailed = false;
            }

            function onHandoffChanged(): void {
                if (UpdateChecker.handoff !== UpdateChecker.Handoff.Pending)
                    root.awaitingStart = false;
            }

            function onLastResultStatusChanged(): void {
                if (UpdateChecker.lastResultStatus !== "")
                    root.launchFailed = false;
            }

            function onCheckingUpdatesChanged(): void {
                if (!UpdateChecker.checkingUpdates)
                    root.pendingBranch = "";
            }

            function onLoadingMoreCommitsChanged(): void {
                if (!UpdateChecker.loadingMoreCommits)
                    root.maybeLoadMore();
            }

            function onCommitsChanged(): void {
                root.maybeLoadMore();
            }

            target: UpdateChecker
        }

        Connections {
            function onTerminalAvailableChanged(): void {
                if (Launch.terminalAvailable)
                    root.launchFailed = false;
            }

            target: Launch
        }

        Variants {
            id: branchVariants

            model: UpdateChecker.availableBranches

            MenuItem {
                required property string modelData

                text: modelData
                icon: "call_split"
            }
        }

        Variants {
            id: holdVariants

            model: [0, 2, 7, 14]

            MenuItem {
                required property int modelData

                text: modelData === 0 ? qsTr("Offer immediately") : qsTr("%1 days").arg(modelData)
                icon: "schedule"
                value: modelData
            }
        }

        Process {
            id: backupListing

            command: ["sh", "-c", 'ls -1t "$1" 2>/dev/null | head -n 1', "--", Paths.absolutePath(root.backupDir)]
            running: UpdateChecker.loaded
            stdout: StdioCollector {
                onStreamFinished: root.lastBackup = text.trim()
            }
        }

        Process {
            id: backupFolderProcess

            command: ["sh", "-c",
                'dir="$1"; shift; mkdir -p "$dir" && exec "$@" "$dir"',
                "--",
                Paths.absolutePath(root.backupDir)
            ].concat(GlobalConfig.general.apps.explorer)
            onExited: code => {
                if (code !== 0)
                    root.backupError = qsTr("Couldn't open the folder. It is at %1").arg(root.backupDir);
            }
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        UpdateHero {
            Layout.fillWidth: true
            status: root.status
            onAction: key => root.runAction(key)
        }

        UpdateIdentity {
            Layout.fillWidth: true
            heldUntilMs: root.status.heldUntilMs === undefined ? 0 : root.status.heldUntilMs
        }

        UpdateHistory {
            Layout.fillWidth: true
            entries: root.entries
            channel: UpdateChecker.currentBranch
            installedShort: UpdateChecker.installedShort
            offBranch: UpdateChecker.localOffBranch
            behindCount: UpdateChecker.pendingCount
            expanded: root.historyExpanded
            showHousekeeping: root.historyHousekeeping
            selectable: !UpdateChecker.packagedUpdate
            onInstallRequested: entryId => root.selectEntry(entryId)
            onOpenUrl: url => Qt.openUrlExternally(url)
            onExpandRequested: value => {
                root.historyExpanded = value;
                if (value)
                    root.maybeLoadMore();
            }
            onHousekeepingRequested: value => {
                root.historyHousekeeping = value;
                root.maybeLoadMore();
            }
        }

        UpdateNotes {
            Layout.fillWidth: true
            visible: UpdateChecker.versionSummaryMode && (root.notesText !== "" || root.releaseUrl !== "")
            title: qsTr("What's new")
            body: root.notesText
            url: root.releaseUrl
        }

        UpdateRuns {
            Layout.fillWidth: true
            lines: UpdateChecker.logLines
            limit: 3
        }

        UpdateDetails {
            id: detailsSection

            expanded: root.detailsExpanded
            onToggled: root.detailsExpanded = !root.detailsExpanded

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.large

                SettingsSection {
                    Layout.fillWidth: true
                    title: qsTr("Update")
                    firstGroup: true

                    ToggleRow {
                        first: true
                        last: !GlobalConfig.general.checkUpdates
                        text: qsTr("Automatic Updates")
                        subtext: qsTr("Checked every 30 minutes, and once when the shell starts")
                        checked: GlobalConfig.general.checkUpdates
                        onToggled: GlobalConfig.general.checkUpdates = checked
                    }

                    SelectRow {
                        visible: GlobalConfig.general.checkUpdates
                        enabled: !root.branchDataLoading
                        label: qsTr("Update channel")
                        subtext: UpdateChecker.currentBranch === "main" ? qsTr("Stable releases") : qsTr("Development builds (may be unstable)")
                        menuItems: root.branchItems
                        active: root.activeBranchItem
                        fallbackText: UpdateChecker.currentBranch
                        fallbackIcon: "call_split"
                        onSelected: function(item) {
                            if (item.text === UpdateChecker.currentBranch)
                                return;
                            root.selectedVersionId = "";
                            root.pendingBranch = item.text;
                            UpdateChecker.checkNow(item.text);
                        }
                    }

                    SelectRow {
                        visible: GlobalConfig.general.checkUpdates && UpdateChecker.currentBranch === "main"
                        label: qsTr("Wait before offering a release")
                        subtext: qsTr("A new release is offered once it has settled")
                        menuItems: holdVariants.instances
                        active: root.holdItem
                        fallbackText: qsTr("%1 days").arg(GlobalConfig.general.updates.holdDays)
                        fallbackIcon: "schedule"
                        onSelected: function(item) {
                            const days = parseInt(item.value);
                            if (!isNaN(days))
                                GlobalConfig.general.updates.holdDays = days;
                        }
                    }

                    ToggleRow {
                        last: true
                        visible: GlobalConfig.general.checkUpdates
                        text: qsTr("System packages")
                        subtext: qsTr("Also notify about distribution and Flatpak updates. Turn off if your system already does")
                        checked: GlobalConfig.general.checkSystemUpdates
                        onToggled: GlobalConfig.general.checkSystemUpdates = checked
                    }
                }

                ConnectedRect {
                    Layout.fillWidth: true
                    first: true
                    last: true
                    implicitHeight: safety.implicitHeight + Tokens.padding.medium * 2

                    ColumnLayout {
                        id: safety

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: root.inset
                        anchors.rightMargin: root.inset
                        anchors.topMargin: Tokens.padding.medium
                        spacing: Tokens.spacing.extraSmall

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                fontStyle: Tokens.font.icon.small
                                text: "history"
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Undo point")
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                text: root.undoText
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurface
                                elide: Text.ElideLeft
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                fontStyle: Tokens.font.icon.small
                                text: "system_update_alt"
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Next")
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                text: root.targetText
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurface
                                elide: Text.ElideRight
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                fontStyle: Tokens.font.icon.small
                                text: UpdateChecker.verifyStatus === "failed" ? "error" : UpdateChecker.verifyStatus === "ok" ? "check_circle" : "info"
                                color: UpdateChecker.verifyStatus === "failed" ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Install check")
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                text: root.verifyText
                                font: NexusStyle.secondaryFont
                                color: UpdateChecker.verifyStatus === "failed" ? Colours.palette.m3error : Colours.palette.m3onSurface
                                elide: Text.ElideRight
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                fontStyle: Tokens.font.icon.small
                                text: "folder"
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("Backup folder")
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            StyledText {
                                visible: root.backupError !== ""
                                text: root.backupError
                                font: NexusStyle.secondaryFont
                                color: Colours.palette.m3error
                                elide: Text.ElideRight
                            }

                            TextButton {
                                text: qsTr("Open")
                                type: TextButton.Text
                                font: NexusStyle.secondaryFont
                                horizontalPadding: Tokens.padding.medium
                                verticalPadding: Tokens.padding.extraSmall
                                onClicked: {
                                    root.backupError = "";
                                    backupFolderProcess.running = true;
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Item {
                        Layout.fillWidth: true
                    }

                    TextButton {
                        text: qsTr("Troubleshooting")
                        type: TextButton.Text
                        font: NexusStyle.secondaryFont
                        horizontalPadding: Tokens.padding.medium
                        verticalPadding: Tokens.padding.extraSmall
                        onClicked: Qt.openUrlExternally("https://github.com/caelestia-kde/caelestia/blob/main/docs/TROUBLESHOOTING.md#10-update-issues")
                    }
                }
            }
        }

        UpdateConfirmDialog {
            id: confirmDialog

            toVersion: root.selection !== null ? root.selection.label : ""
            fromVersion: UpdateChecker.currentVersion !== "unknown" ? UpdateChecker.currentVersion : ""
            onConfirmed: root.launchUpdater()
        }
    }
}
