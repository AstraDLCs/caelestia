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
// plugins that failed to load, and the issues found in the config. It is where "Config loaded
// with N issues" and the recovery notice both lead.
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
    readonly property var issues: root.checks.filter(check => check.status === "error" || check.status === "warning")
    readonly property var fixedChecks: root.checks.filter(check => check.fixed === true)
    readonly property bool scanning: ShellHealth.doctorRunning
    property bool showAllChecks: false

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
        return groups.map(group => {
            var title = group.category;
            if (group.errors > 0)
                title += " · " + (group.errors === 1 ? qsTr("1 error") : qsTr("%1 errors").arg(group.errors));
            if (group.warnings > 0)
                title += " · " + (group.warnings === 1 ? qsTr("1 warning") : qsTr("%1 warnings").arg(group.warnings));
            return { id: group.category, title: title, checks: group.checks };
        });
    }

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
            return root.summary.warning === 1 ? qsTr("1 warning") : qsTr("%1 warnings").arg(root.summary.warning);
        return qsTr("All good");
    }
    readonly property string doctorDetail: {
        if (ShellHealth.doctorError !== "")
            return ShellHealth.doctorError;
        if (root.report === null)
            return root.scanning ? qsTr("Looking for problems in the shell.") : qsTr("Run the checks to look for problems.");
        let text = qsTr("%1 errors, %2 warnings, %3 ok").arg(root.summary.error).arg(root.summary.warning).arg(root.summary.ok);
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
    readonly property string doctorWhen: {
        if (ShellHealth.doctorAt <= 0)
            return "";
        const ago = qsTr("%1 ago").arg(UpdateStatus.formatDuration(UpdateStatus.now - ShellHealth.doctorAt));
        return `${Time.locale.toString(new Date(ShellHealth.doctorAt), "d MMM yyyy, HH:mm")} · ${ago}`;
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

    // Reads UpdateStatus.now as well as the stamp, so the relative half follows the clock the
    // rest of the settings read from rather than the moment the page opened.
    function _when(seconds): string {
        if (seconds <= 0)
            return qsTr("never");
        const ago = qsTr("%1 ago").arg(UpdateStatus.formatDuration(UpdateStatus.now - seconds * 1000));
        return `${Time.locale.toString(new Date(seconds * 1000), "d MMM yyyy, HH:mm")} · ${ago}`;
    }

    function _statusIcon(status): string {
        switch (status) {
        case "error":
            return "error";
        case "warning":
            return "warning";
        case "ok":
            return "check_circle";
        case "info":
            return "info";
        case "skipped":
            return "remove_circle_outline";
        default:
            return "help";
        }
    }

    function _statusLabel(status): string {
        switch (status) {
        case "error":
            return qsTr("Error");
        case "warning":
            return qsTr("Warning");
        case "ok":
            return qsTr("OK");
        case "info":
            return qsTr("Info");
        case "skipped":
            return qsTr("Skipped");
        default:
            return "";
        }
    }

    function _statusColour(status): color {
        switch (status) {
        case "error":
            return Colours.palette.m3error;
        case "warning":
            return Colours.palette.m3tertiary;
        case "ok":
            return Colours.palette.m3primary;
        default:
            return Colours.palette.m3onSurfaceVariant;
        }
    }

    function _copyCommand(command): void {
        Quickshell.clipboardText = command;
        Toaster.toast(qsTr("Command copied"), qsTr("Run it in a terminal to fix this issue."), "content_copy");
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

        SettingsSection {
            title: qsTr("Health")

            action: SectionAction {
                text: root.scanning ? qsTr("Checking…") : qsTr("Run checks")
                onClicked: {
                    if (!root.scanning)
                        ShellHealth.refreshDoctor();
                }
            }

            SettingsRow {
                icon: root.doctorIcon
                iconColour: root.doctorColour
                label: root.doctorTitle
                subtext: root.doctorDetail
                wrapSubtext: true
            }

            SettingsRow {
                visible: root.doctorWhen !== ""
                icon: "schedule"
                label: qsTr("Last checked")
                readout: root.doctorWhen
            }
        }

        SettingsSection {
            title: qsTr("This start")

            SettingsRow {
                icon: root.clean ? "check_circle" : "health_and_safety"
                iconColour: root.clean ? Colours.palette.m3primary : Colours.palette.m3error
                label: root.statusTitle
                subtext: root.statusDetail
                wrapSubtext: true
            }

            SettingsRow {
                icon: "commit"
                label: qsTr("Build")
                readout: ShellHealth.commit === "" ? (CUtils.version ? `v${CUtils.version}` : qsTr("unknown")) : ShellHealth.commit
            }

            SettingsRow {
                icon: "schedule"
                label: qsTr("Last healthy start")
                readout: root.healthyWhen
            }

            SettingsRow {
                icon: "restart_alt"
                label: qsTr("Failed starts in a row")
                readout: String(ShellHealth.streak)
            }
        }

        SettingsSection {
            title: qsTr("Needs attention")
            visible: root.report !== null

            Repeater {
                model: root.issues

                delegate: SettingsRow {
                    id: checkRow

                    required property var modelData

                    readonly property bool canFix: modelData.fix !== null && modelData.fix !== undefined
                        && (modelData.fix.kind === "auto" || modelData.fix.kind === "explicit")
                    readonly property bool canCopy: modelData.fix !== null && modelData.fix !== undefined
                        && modelData.fix.kind === "manual" && modelData.fix.command !== ""

                    icon: root._statusIcon(modelData.status)
                    iconColour: root._statusColour(modelData.status)
                    label: modelData.title
                    subtext: {
                        let text = modelData.detail || "";
                        if (canCopy)
                            text += (text.length > 0 ? "\n" : "") + modelData.fix.command;
                        return text;
                    }
                    wrapSubtext: true

                    TextButton {
                        visible: checkRow.canFix
                        text: modelData.fix ? modelData.fix.label : qsTr("Fix")
                        type: TextButton.Tonal
                        enabled: !root.scanning
                        onClicked: ShellHealth.fixCheck(modelData.id)
                    }

                    TextButton {
                        visible: checkRow.canCopy
                        text: qsTr("Copy command")
                        type: TextButton.Text
                        onClicked: root._copyCommand(modelData.fix.command)
                    }
                }
            }

            SettingsRow {
                visible: root.issues.length === 0
                icon: "check_circle"
                iconColour: Colours.palette.m3primary
                label: qsTr("Nothing needs attention")
                subtext: root.checks.length > 0 ? qsTr("Every check passed or was skipped.") : qsTr("No checks were run.")
            }
        }

        SettingsSection {
            title: qsTr("Fixed automatically")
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
            title: qsTr("All checks")
            visible: root.report !== null && root.checks.length > 0

            ToggleRow {
                text: qsTr("Show all checks")
                subtext: qsTr("%1 checks in total, %2 need attention").arg(root.checks.length).arg(root.issues.length)
                checked: root.showAllChecks
                onToggled: root.showAllChecks = checked
            }
        }

        Repeater {
            model: root.showAllChecks ? root.categoryGroups : []

            delegate: ColumnLayout {
                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.large

                SettingsSection {
                    title: modelData.title

                    Repeater {
                        model: modelData.checks

                        delegate: SettingsRow {
                            required property var modelData

                            icon: root._statusIcon(modelData.status)
                            iconColour: root._statusColour(modelData.status)
                            label: modelData.title
                            subtext: modelData.detail
                            wrapSubtext: true
                            readout: root._statusLabel(modelData.status)
                        }
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Last recovery")
            visible: ShellHealth.recovery !== null

            SettingsRow {
                icon: "health_and_safety"
                iconColour: Colours.palette.m3error
                label: ShellHealth.recoveryTitle
                subtext: ShellHealth.recoveryDetail
                wrapSubtext: true
            }

            SettingsRow {
                icon: "today"
                label: qsTr("When")
                readout: ShellHealth.recovery === null ? qsTr("never") : root._when(ShellHealth.recovery.epoch)
            }
        }

        SettingsSection {
            title: qsTr("Last crash")

            SettingsRow {
                visible: root.crash !== null
                icon: "error"
                iconColour: Colours.palette.m3error
                label: qsTr("What happened")
                readout: ShellHealth.crashText
                subtext: root.crash === null ? "" : root.crash.detail
                wrapSubtext: true
            }

            SettingsRow {
                visible: root.crash !== null
                icon: "today"
                label: qsTr("When")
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
                visible: root.crash === null
                icon: "check_circle"
                iconColour: Colours.palette.m3onSurfaceVariant
                label: qsTr("No crash recorded")
                subtext: qsTr("The shell has not had to recover from a crash yet.")
            }
        }

        SettingsSection {
            title: qsTr("Plugins that failed to load")

            Repeater {
                model: root.failures

                delegate: SettingsRow {
                    required property var modelData

                    icon: "extension_off"
                    iconColour: Colours.palette.m3error
                    label: modelData.name
                    subtext: modelData.error
                    wrapSubtext: true

                    TextButton {
                        visible: modelData.enabled
                        text: qsTr("Turn off")
                        type: TextButton.Text
                        onClicked: PluginLoader.setPluginEnabled(modelData.id, false)
                    }
                }
            }

            SettingsRow {
                visible: root.failures.length === 0
                icon: "check_circle"
                iconColour: Colours.palette.m3onSurfaceVariant
                label: qsTr("Every installed plugin loaded")
            }
        }

        SettingsSection {
            title: qsTr("Config issues")
            description: qsTr("Options the shell could not read. They keep their defaults until fixed.")

            Repeater {
                model: root.diagnostics

                delegate: SettingsRow {
                    required property var modelData

                    icon: "rule_settings"
                    iconColour: Colours.palette.m3error
                    label: modelData.option === "" ? qsTr("Config") : modelData.option
                    subtext: modelData.message
                    wrapSubtext: true
                }
            }

            SettingsRow {
                visible: root.diagnostics.length === 0
                icon: "check_circle"
                iconColour: Colours.palette.m3onSurfaceVariant
                label: qsTr("Nothing to fix")
            }
        }

        RowLayout {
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

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                visible: PluginLoader.safeMode
                text: qsTr("Turn plugins back on")
                type: TextButton.Filled
                onClicked: ShellHealth.turnPluginsBackOn()
            }

            TextButton {
                visible: root.crash !== null || root.recovery !== null
                text: qsTr("Clear record")
                onClicked: ShellHealth.clearRecord()
            }
        }
    }
}
