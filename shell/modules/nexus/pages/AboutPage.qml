import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.services.api
import qs.utils
import qs.modules.nexus
import qs.modules.nexus.common

PageBase {
    id: root

    property string quickshellVersion
    property string cliVersion
    property string exportStatus: qsTr("Save shell.json as YAML")

    readonly property int pluginCount: CaelestiaApi.plugins.available.count

    title: qsTr("About")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Process {
            running: true
            command: ["quickshell", "--version"]
            stdout: StdioCollector {
                onStreamFinished: root.quickshellVersion = text.trim().split(" ")[1] ?? ""
            }
        }

        Process {
            id: exportProc

            command: ["python3", Quickshell.shellPath("scripts/export_config.py"), Paths.config, Paths.state]
            onExited: code => {
                root.exportStatus = code === 0 ? qsTr("Saved to shell.yaml") : qsTr("Export failed");
            }
        }

        Process {
            running: true
            command: ["sh", "-c", "caelestia --version 2>/dev/null"]
            stdout: StdioCollector {
                onStreamFinished: {
                    const m = text.match(/^caelestia\s+(\S+)/);
                    root.cliVersion = m ? m[1] : "";
                }
            }
        }
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: hero.implicitHeight + Tokens.padding.extraLarge * 2

            ColumnLayout {
                id: hero

                anchors.centerIn: parent
                width: parent.width - Tokens.padding.largeIncreased * 2
                spacing: Tokens.spacing.small

                AnimatedLogo {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: implicitWidth
                    Layout.preferredHeight: implicitHeight
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: Tokens.spacing.small
                    text: "Caelestia KDE"
                    font: Tokens.font.headline.builders.large.width(110).build()
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: CUtils.version ? `v${CUtils.version}` : "…"
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.medium
                }
            }
        }

        SettingsSection {
            title: qsTr("System")

            SettingsRow {
                label: qsTr("Hostname")
                readout: SysInfo.hostname
            }

            SettingsRow {
                label: qsTr("Device")
                readout: SysInfo.device
            }

            SettingsRow {
                label: qsTr("Distro")
                readout: SysInfo.osPrettyName || SysInfo.osName
            }

            SettingsRow {
                label: qsTr("Kernel")
                readout: SysInfo.kernel
            }

            SettingsRow {
                label: qsTr("Firmware")
                readout: SysInfo.firmware
            }
        }

        SettingsSection {
            title: qsTr("Software")

            SettingsRow {
                label: qsTr("Shell")
                readout: CUtils.version || "…"
            }

            SettingsRow {
                label: qsTr("CLI")
                readout: root.cliVersion || "…"
            }

            SettingsRow {
                label: qsTr("Quickshell")
                readout: root.quickshellVersion || "…"
            }

            SettingsRow {
                label: qsTr("Qt")
                readout: CUtils.qtVersion || "…"
            }

            NavRow {
                icon: "extension"
                label: qsTr("Plugins")
                status: qsTr("%1 installed").arg(root.pluginCount)
                pageKey: "plugins"
                onClicked: root.nState.goToSubPage(PageRegistry.indexForKey("plugins"), "plugins")
            }
        }

        SettingsSection {
            title: qsTr("Advanced")

            ToggleRow {
                text: qsTr("Debug Mode")
                subtext: qsTr("Enable verbose debug logging for troubleshooting. Run 'caelestia shell -l' to view.")
                checked: GlobalConfig.general.debugLogs
                onClicked: GlobalConfig.general.debugLogs = !GlobalConfig.general.debugLogs
            }

            NavRow {
                icon: "file_download"
                label: qsTr("Export configuration")
                status: root.exportStatus
                onClicked: {
                    root.exportStatus = qsTr("Exporting...");
                    exportProc.running = true;
                }
            }
        }

        SettingsSection {
            title: qsTr("Uninstall")

            NavRow {
                icon: "delete_forever"
                label: qsTr("Uninstall Caelestia")
                status: {
                    if (Uninstaller.state === "probing")
                        return qsTr("Checking for the uninstaller…");
                    if (Uninstaller.state === "script")
                        return qsTr("Remove the shell, its configs and its services");
                    if (Uninstaller.state === "package")
                        return qsTr("This install belongs to a package. Remove it with: %1").arg(Uninstaller.manualCommand);
                    return qsTr("No uninstaller was found. Remove the install with your package manager.");
                }
                onClicked: uninstallDialog.open()
            }

            UninstallDialog {
                id: uninstallDialog

                state: Uninstaller.state
                manualCommand: Uninstaller.manualCommand
                onConfirmed: Uninstaller.launch()
            }
        }
    }
}
