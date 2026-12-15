pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.Settings
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus
import qs.modules.nexus.common

// Everything the shell knows about its own last starts, in one place: the health ledger
// shell/scripts/shell-health.sh keeps, the plugins that failed to load, and the issues found
// in the config. It is where "Config loaded with N issues" and the recovery notice both lead.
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
    readonly property var recovery: ShellHealth.recovery
    readonly property var crash: ShellHealth.crash

    readonly property bool clean: !PluginLoader.safeMode && root.failures.length === 0 && root.diagnostics.length === 0

    readonly property string statusTitle: root.recovery !== null ? root.recoveryTitle : (PluginLoader.safeMode ? qsTr("Safe mode") : qsTr("Running"))
    readonly property string recoveryTitle: {
        if (root.recovery === null)
            return "";
        if (root.recovery.kind === "rolled-back")
            return qsTr("Rolled back");
        if (root.recovery.kind === "native-crash")
            return qsTr("Restarted without plugins");
        return qsTr("Needed safe mode");
    }
    readonly property string statusDetail: {
        if (root.recovery !== null) {
            if (root.recovery.kind === "rolled-back")
                return root.recovery.detail === "" ? qsTr("The update did not start, so the previous build was put back.") : qsTr("The update to %1 did not start, so the previous build was put back.").arg(root.recovery.detail);
            return root.recovery.kind === "native-crash" ? qsTr("The shell crashed twice in a row, so it was started with plugins turned off.") : qsTr("The shell failed to start 3 times in a row, so it was started with plugins turned off.");
        }
        if (PluginLoader.safeMode)
            return qsTr("Plugins are turned off.");
        if (root.clean)
            return qsTr("%1 plugins loaded, nothing failed.").arg(PluginLoader.loadedCount);
        return qsTr("%1 plugins loaded, %2 need attention.").arg(PluginLoader.loadedCount).arg(root.failures.length + root.diagnostics.length);
    }
    readonly property string crashWhen: root._when(root.crash === null ? 0 : root.crash.epoch)
    readonly property string healthyWhen: root._when(ShellHealth.healthyAt)

    function _when(seconds): string {
        if (seconds <= 0)
            return qsTr("never");
        return `${Qt.formatDateTime(new Date(seconds * 1000), "d MMM yyyy, HH:mm")} (${root._ago(seconds)})`;
    }

    function _ago(seconds): string {
        const minutes = Math.max(0, Math.round(Date.now() / 1000 - seconds));
        if (minutes < 2)
            return qsTr("just now");
        if (minutes < 60)
            return qsTr("%1 min ago").arg(minutes);
        const hours = Math.round(minutes / 60);
        if (hours < 24)
            return hours === 1 ? qsTr("an hour ago") : qsTr("%1 hours ago").arg(hours);
        const days = Math.round(hours / 24);
        return days === 1 ? qsTr("yesterday") : qsTr("%1 days ago").arg(days);
    }

    function _diagnosticType(type): string {
        try {
            return DiagnosticType.toString(type);
        } catch (e) {
            return String(type);
        }
    }

    title: qsTr("Shell health")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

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
            title: qsTr("Last crash")

            SettingsRow {
                visible: root.crash !== null
                icon: "error"
                iconColour: Colours.palette.m3error
                label: qsTr("What happened")
                readout: root.crash === null ? "" : root.crash.result
                subtext: root.crash === null ? "" : `${root.crash.status}${root.crash.detail === "" ? "" : ` - ${root.crash.detail}`}`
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
            Layout.fillWidth: true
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
            Layout.fillWidth: true
            title: qsTr("Config issues")
            description: qsTr("Options the shell could not read. They keep their defaults until fixed.")

            Repeater {
                model: root.diagnostics

                delegate: SettingsRow {
                    required property var modelData

                    icon: "rule_settings"
                    iconColour: Colours.palette.m3error
                    label: modelData.option === "" ? qsTr("Config") : modelData.option
                    subtext: `${root._diagnosticType(modelData.type)}: ${modelData.message}`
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
