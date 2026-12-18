pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus
import qs.modules.nexus.common

// Everything the shell knows about itself in one place: the doctor report from
// shell/scripts/shell-doctor.py, the health ledger shell/scripts/shell-health.sh keeps, the
// plugins that failed to load, and the issues found in the config.
PageBase {
    id: root

    readonly property var diagnostics: GlobalConfig.diagnostics
    readonly property var failures: Object.keys(PluginLoader.loadErrors).map(key => {
        const plugin = PluginLoader.pluginById(key);
        return {
            id: plugin === null ? key : (plugin.id || plugin.name),
            name: plugin === null ? key : plugin.name,
            error: PluginLoader.loadErrors[key],
            enabled: plugin !== null && plugin.enabled
        };
    })
    readonly property var crash: ShellHealth.crash
    readonly property var report: ShellHealth.doctor
    readonly property var checks: root.report !== null && root.report.checks ? root.report.checks : []
    readonly property var summary: root.report !== null && root.report.summary
        ? root.report.summary
        : ({ ok: 0, info: 0, warning: 0, error: 0, skipped: 0, fixed: 0 })
    readonly property var orderedIssues: {
        const errors = root.checks.filter(check => check.status === "error");
        const warnings = root.checks.filter(check => check.status === "warning");
        return errors.concat(warnings);
    }
    readonly property var fallbackIssues: {
        const out = [];
        if (root.diagnostics.length > 0 && !root._hasIssueCheck("config.live-diagnostics")) {
            const evidence = [];
            let invalid = 0;
            for (let i = 0; i < root.diagnostics.length; i++) {
                const item = root.diagnostics[i];
                const option = String(item.option ?? "");
                const message = String(item.message ?? "");
                if (option !== "")
                    invalid++;
                evidence.push(option === "" ? message : option + ": " + message);
            }
            const count = Math.max(1, invalid);
            out.push({
                id: "config-live-fallback",
                fixCheckId: "config.live-diagnostics",
                category: "Config",
                title: count === 1 ? qsTr("1 config option could not be read") : qsTr("%1 config options could not be read").arg(count),
                detail: qsTr("The shell is using defaults for these options."),
                evidence: evidence,
                status: "warning",
                fix: {
                    kind: "explicit",
                    route: "doctor",
                    action: "remove_config_options",
                    label: count === 1 ? qsTr("Remove invalid option") : qsTr("Remove invalid options"),
                    command: "caelestia doctor --fix config.live-diagnostics",
                    ui: "open_config",
                    uiTarget: ShellHealth.configFile
                }
            });
        }
        if (root.failures.length > 0 && !root._hasIssueCheck("plugins.load-errors")) {
            for (let i = 0; i < root.failures.length; i++) {
                const failure = root.failures[i];
                out.push({
                    id: "plugin-failure." + failure.id,
                    fixCheckId: "",
                    category: "Plugins",
                    title: qsTr("Plugin %1 failed to load").arg(failure.name),
                    detail: failure.error,
                    evidence: [failure.error],
                    status: "error",
                    fix: {
                        kind: "explicit",
                        route: "shell",
                        action: "disable_plugin",
                        label: qsTr("Turn off plugin"),
                        target: failure.id,
                        command: ""
                    }
                });
            }
        }
        return out;
    }
    readonly property var issues: root.orderedIssues.concat(root.fallbackIssues)
    readonly property var fixedChecks: root.checks.filter(check => check.fixed === true)
    readonly property bool scanning: ShellHealth.doctorRunning
    readonly property var safeFixIds: root.orderedIssues.filter(check => ShellHealth.isSafeFix(check.fix)).map(check => check.id)
    readonly property var categoryGroups: {
        const groups = [];
        const byName = {};
        for (const check of root.checks) {
            if (!byName[check.category]) {
                byName[check.category] = { category: check.category, checks: [], errors: 0, warnings: 0 };
                groups.push(byName[check.category]);
            }
            const group = byName[check.category];
            group.checks.push(check);
            if (check.status === "error")
                group.errors++;
            else if (check.status === "warning")
                group.warnings++;
        }
        return groups;
    }

    property bool showAllChecks: false
    property var expandedCategories: ({})

    readonly property string doctorTitle: {
        if (root.scanning && root.report === null)
            return qsTr("Checking the shell");
        if (ShellHealth.doctorError !== "")
            return qsTr("The health check failed");
        if (root.report === null)
            return qsTr("Not checked yet");
        if (root.summary.error > 0)
            return root.summary.error === 1 ? qsTr("1 problem needs attention") : qsTr("%1 problems need attention").arg(root.summary.error);
        if (root.summary.warning > 0)
            return root.summary.warning === 1 ? qsTr("1 issue needs attention") : qsTr("%1 issues need attention").arg(root.summary.warning);
        return qsTr("Shell is healthy");
    }
    readonly property string doctorDetail: {
        if (ShellHealth.doctorError !== "")
            return ShellHealth.doctorError;
        if (root.report === null)
            return root.scanning ? qsTr("Looking for problems in the shell.") : qsTr("Run the checks to look for problems.");
        let text = qsTr("%1 errors · %2 warnings · %3 passed").arg(root.summary.error).arg(root.summary.warning).arg(root.summary.ok);
        if (root.summary.skipped > 0)
            text += " · " + qsTr("%1 skipped").arg(root.summary.skipped);
        if (root.summary.fixed > 0)
            text += " · " + qsTr("%1 fixed").arg(root.summary.fixed);
        return text;
    }
    readonly property string doctorIcon: {
        if (ShellHealth.doctorError !== "")
            return "error";
        if (root.report === null)
            return root.scanning ? "hourglass_top" : "health_and_safety";
        if (root.summary.error > 0)
            return "error";
        if (root.summary.warning > 0)
            return "warning";
        return "check_circle";
    }
    readonly property color doctorColour: {
        if (ShellHealth.doctorError !== "" || (root.report !== null && root.summary.error > 0))
            return Colours.palette.m3error;
        if (root.report !== null && root.summary.warning > 0)
            return Colours.palette.m3tertiary;
        if (root.report !== null)
            return Colours.palette.m3primary;
        return Colours.palette.m3onSurfaceVariant;
    }
    readonly property real healthProgress: {
        if (ShellHealth.doctorError !== "" || root.report === null)
            return 0;
        const scoreable = root.summary.ok + root.summary.info + root.summary.warning + root.summary.error;
        if (scoreable <= 0)
            return 1;
        return (root.summary.ok + root.summary.info) / scoreable;
    }
    readonly property string doctorWhen: {
        if (ShellHealth.doctorAt <= 0)
            return "";
        const ago = qsTr("%1 ago").arg(UpdateStatus.formatDuration(UpdateStatus.now - ShellHealth.doctorAt));
        return `${Time.locale.toString(new Date(ShellHealth.doctorAt), "d MMM yyyy, HH:mm")} · ${ago}`;
    }
    readonly property string lastCheckedText: {
        if (root.doctorWhen !== "")
            return qsTr("Last checked %1").arg(root.doctorWhen);
        if (root.scanning)
            return qsTr("Checking now…");
        return qsTr("Not checked yet");
    }
    readonly property bool clean: !PluginLoader.safeMode && root.failures.length === 0 && root.diagnostics.length === 0
    readonly property string statusTitle: PluginLoader.safeMode ? (ShellHealth.recoveryTitle !== "" ? ShellHealth.recoveryTitle : qsTr("Safe mode")) : qsTr("Running")
    readonly property string statusDetail: {
        if (PluginLoader.safeMode)
            return ShellHealth.recoveryDetail !== "" ? ShellHealth.recoveryDetail : qsTr("Plugins are turned off.");
        if (root.clean)
            return qsTr("%1 plugins on, nothing failed.").arg(PluginLoader.enabledCount);
        return qsTr("%1 plugins on, %2 need attention.").arg(PluginLoader.enabledCount).arg(root.failures.length + root.diagnostics.length);
    }
    readonly property string crashWhen: root._when(root.crash === null ? 0 : root.crash.epoch)
    readonly property string healthyWhen: root._when(ShellHealth.healthyAt)
    readonly property var startMetrics: [
        {
            icon: root.clean ? "check_circle" : "health_and_safety",
            colour: root.clean ? Colours.palette.m3primary : Colours.palette.m3error,
            label: qsTr("Status"),
            value: root.statusTitle,
            detail: root.statusDetail
        },
        {
            icon: "commit",
            colour: Colours.palette.m3onSurfaceVariant,
            label: qsTr("Build"),
            value: ShellHealth.commit === "" ? (CUtils.version ? `v${CUtils.version}` : qsTr("unknown")) : ShellHealth.commit,
            detail: ""
        },
        {
            icon: "schedule",
            colour: Colours.palette.m3onSurfaceVariant,
            label: qsTr("Last healthy start"),
            value: root.healthyWhen,
            detail: ""
        },
        {
            icon: "restart_alt",
            colour: ShellHealth.streak > 0 ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant,
            label: qsTr("Failed starts in a row"),
            value: String(ShellHealth.streak),
            detail: ""
        }
    ]

    // Reads UpdateStatus.now as well as the stamp, so the relative half follows the clock the
    // rest of the settings read from rather than the moment the page opened.
    function _when(seconds): string {
        if (seconds <= 0)
            return qsTr("never");
        const ago = qsTr("%1 ago").arg(UpdateStatus.formatDuration(UpdateStatus.now - seconds * 1000));
        return `${Time.locale.toString(new Date(seconds * 1000), "d MMM yyyy, HH:mm")} · ${ago}`;
    }

    function _hasIssueCheck(id): bool {
        for (const check of root.checks) {
            if (check.id === id && (check.status === "error" || check.status === "warning"))
                return true;
        }
        return false;
    }

    function _fixId(issue): string {
        if (issue === null || issue === undefined)
            return "";
        const id = String(issue.fixCheckId ?? "");
        return id !== "" ? id : String(issue.id ?? "");
    }

    function _isBusy(issue): bool {
        return ShellHealth.fixingId === root._fixId(issue);
    }

    function _fixOutcome(issue): var {
        const id = root._fixId(issue);
        if (ShellHealth.fixOutcome === null || ShellHealth.fixOutcome === undefined)
            return null;
        return ShellHealth.fixOutcome.id === id ? ShellHealth.fixOutcome : null;
    }

    function _categoryExpanded(category): bool {
        return root.showAllChecks || root.expandedCategories[category] === true;
    }

    function _toggleAll(): void {
        root.showAllChecks = !root.showAllChecks;
        root.expandedCategories = ({});
    }

    function _toggleCategory(category): void {
        if (root.showAllChecks) {
            const next = {};
            for (const group of root.categoryGroups)
                next[group.category] = group.category !== category;
            root.showAllChecks = false;
            root.expandedCategories = next;
            return;
        }
        const next = Object.assign({}, root.expandedCategories);
        next[category] = !next[category];
        root.expandedCategories = next;
    }

    function _fixIssue(issue): void {
        const fix = issue.fix;
        if (fix !== null && fix !== undefined && fix.route === "shell" && fix.action === "disable_plugin") {
            PluginLoader.setPluginEnabled(String(fix.target ?? ""), false);
            Toaster.toast(qsTr("Plugin turned off"), qsTr("The plugin was disabled so the shell can start cleanly."), "extension_off");
            if (!ShellHealth.doctorRunning)
                ShellHealth.refreshDoctor();
            return;
        }
        ShellHealth.fixCheck(root._fixId(issue));
    }

    function _runUi(fix): void {
        if (fix === null || fix === undefined)
            return;
        if (fix.ui === "open_page") {
            const target = String(fix.uiTarget ?? fix.target ?? "");
            if (target === "")
                return;
            const idx = PageCompRegistry.categoryIdxForKey(target);
            if (idx >= 0)
                root.nState.goTo(idx, target);
            return;
        }
        ShellHealth.openFixTarget(fix);
    }

    function _copyCommand(command): void {
        if (String(command ?? "") === "")
            return;
        Quickshell.clipboardText = command;
        Toaster.toast(qsTr("Command copied"), qsTr("Run it in a terminal if you prefer to fix this by hand."), "content_copy");
    }

    title: qsTr("Shell health")

    Component.onCompleted: {
        if (ShellHealth.doctor === null && !ShellHealth.doctorRunning)
            ShellHealth.refreshDoctor();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        HealthHero {
            title: root.doctorTitle
            detail: root.doctorDetail
            icon: root.doctorIcon
            accent: root.doctorColour
            progress: root.healthProgress
            summary: root.summary
            scanning: root.scanning
            fixingAll: ShellHealth.fixingAll
            canFixAll: root.safeFixIds.length > 0
            lastChecked: root.lastCheckedText
            onRunRequested: {
                if (!ShellHealth.doctorRunning)
                    ShellHealth.refreshDoctor();
            }
            onFixAllRequested: ShellHealth.fixAllSafe()
        }

        SettingsSection {
            title: qsTr("This start")

            GridLayout {
                Layout.fillWidth: true
                columns: root.width < 620 ? 2 : 4
                columnSpacing: Tokens.spacing.small
                rowSpacing: Tokens.spacing.small

                Repeater {
                    model: root.startMetrics

                    delegate: StyledRect {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        implicitHeight: metric.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.large
                        color: Colours.tPalette.m3surfaceContainer

                        RowLayout {
                            id: metric

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Tokens.padding.medium
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignTop
                                text: modelData.icon
                                color: modelData.colour
                                fontStyle: Tokens.font.icon.small
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.small
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: modelData.value
                                    color: Colours.palette.m3onSurface
                                    font: Tokens.font.body.small
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    visible: modelData.detail !== ""
                                    text: modelData.detail
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.label.small
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Needs attention")
            visible: root.issues.length > 0

            Repeater {
                model: root.issues

                delegate: HealthIssueCard {
                    required property var modelData

                    check: modelData
                    busy: root._isBusy(modelData)
                    scanning: root.scanning || ShellHealth.fixingAll
                    outcome: root._fixOutcome(modelData)
                    onFixRequested: issue => root._fixIssue(issue)
                    onUiRequested: fix => root._runUi(fix)
                    onCopyRequested: text => root._copyCommand(text)
                }
            }
        }

        SettingsSection {
            title: qsTr("Needs attention")
            visible: root.report !== null && root.issues.length === 0

            SettingsRow {
                icon: "check_circle"
                iconColour: Colours.palette.m3primary
                label: qsTr("Everything looks good")
                subtext: qsTr("No issues need attention right now.")
            }
        }

        SettingsSection {
            title: qsTr("Fixed in the last check")
            visible: root.fixedChecks.length > 0

            Repeater {
                model: root.fixedChecks

                delegate: SettingsRow {
                    required property var modelData

                    icon: "auto_fix_high"
                    iconColour: Colours.palette.m3primary
                    label: modelData.title
                    subtext: modelData.detail
                    wrapSubtext: true
                }
            }
        }

        SettingsSection {
            title: qsTr("Checks by area")
            visible: root.report !== null && root.checks.length > 0
            description: qsTr("%1 checks in total").arg(root.checks.length)

            action: SectionAction {
                text: root.showAllChecks ? qsTr("Collapse all") : qsTr("Expand all")
                onClicked: root._toggleAll()
            }

            Repeater {
                model: root.categoryGroups

                delegate: HealthCategoryCard {
                    required property var modelData

                    group: modelData
                    expanded: root._categoryExpanded(modelData.category)
                    onToggleRequested: root._toggleCategory(modelData.category)
                }
            }
        }

        SettingsSection {
            title: qsTr("Recovery and crashes")

            SettingsRow {
                visible: ShellHealth.recovery !== null
                icon: "health_and_safety"
                iconColour: Colours.palette.m3error
                label: ShellHealth.recoveryTitle
                subtext: ShellHealth.recoveryDetail
                wrapSubtext: true

                TextButton {
                    visible: ShellHealth.needsRecoveryWindow
                    text: qsTr("Mark seen")
                    type: TextButton.Text
                    onClicked: ShellHealth.acknowledge()
                }
            }

            SettingsRow {
                visible: ShellHealth.recovery !== null
                icon: "today"
                label: qsTr("Recovered")
                readout: ShellHealth.recovery === null ? qsTr("never") : root._when(ShellHealth.recovery.epoch)
            }

            SettingsRow {
                visible: root.crash !== null
                icon: "error"
                iconColour: Colours.palette.m3error
                label: qsTr("Last crash")
                readout: ShellHealth.crashText
                subtext: root.crash === null ? "" : root.crash.detail
                wrapSubtext: true
            }

            SettingsRow {
                visible: root.crash !== null
                icon: "today"
                label: qsTr("Crashed")
                readout: root.crashWhen
            }

            SettingsRow {
                visible: ShellHealth.lastCrashFolder !== null
                icon: "bug_report"
                label: qsTr("Crash report")
                subtext: ShellHealth.lastCrashFolder === null ? "" : ShellHealth.lastCrashFolder.path
                wrapSubtext: true

                TextButton {
                    text: qsTr("Open folder")
                    type: TextButton.Text
                    onClicked: Launch.exec(["xdg-open", ShellHealth.lastCrashFolder.path])
                }
            }

            SettingsRow {
                visible: ShellHealth.recovery === null && root.crash === null
                icon: "check_circle"
                iconColour: Colours.palette.m3primary
                label: qsTr("No recovery needed")
                subtext: qsTr("The shell has started cleanly.")
            }
        }

        SettingsSection {
            title: qsTr("Share diagnostics")

            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                TextButton {
                    text: qsTr("Copy crash report")
                    type: TextButton.Tonal
                    onClicked: ShellHealth.copyReport()
                }

                TextButton {
                    text: qsTr("Open an issue")
                    onClicked: ShellHealth.openIssue()
                }

                TextButton {
                    text: qsTr("Copy shell log")
                    onClicked: ShellHealth.copyLog()
                }

                TextButton {
                    visible: PluginLoader.safeMode
                    text: qsTr("Turn plugins back on")
                    type: TextButton.Filled
                    onClicked: ShellHealth.turnPluginsBackOn()
                }

                TextButton {
                    visible: root.crash !== null || ShellHealth.recovery !== null
                    text: qsTr("Clear record")
                    onClicked: ShellHealth.clearRecord()
                }
            }
        }
    }
}