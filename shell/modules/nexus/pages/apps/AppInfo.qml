pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property DesktopEntry app: nState.selectedApp
    readonly property bool favouriteByRegex: app && Strings.testRegexPatterns(GlobalConfig.launcher.favouriteApps, app.id)
    readonly property bool hiddenByRegex: app && Strings.testRegexPatterns(GlobalConfig.launcher.hiddenApps, app.id)
    readonly property bool pinnedToDockByRegex: app && DockManager.pinnedByPattern(app.id, DockManager.configuredDock)

    onAppChanged: {
        if (!app)
            nState.closeSubPage();
    }

    title: qsTr("App info")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.large
            spacing: Tokens.spacing.large

            IconImage {
                asynchronous: true
                implicitSize: Math.round(Tokens.font.icon.large.pointSize * 3)
                source: WinIcons.sourceFor(root.app, "", root.app?.id ?? "", 0)
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall / 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.app?.name ?? ""
                    font: Tokens.font.title.medium
                    wrapMode: Text.WordWrap
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text
                    text: (root.app?.comment || root.app?.genericName) ?? ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    wrapMode: Text.WordWrap
                }
            }
        }

        SettingsSection {
            title: qsTr("Taskbar & Dock")

            ToggleRow {
                text: qsTr("Pin to dock")
                subtext: root.pinnedToDockByRegex ? qsTr("Pinned by a pattern instead of this switch") : qsTr("Show on the dock even when not running")
                enabled: !root.pinnedToDockByRegex
                checked: root.app && DockManager.isPinned(root.app.id, DockManager.configuredDock)
                onToggled: {
                    if (!root.app?.id)
                        return;
                    if (checked)
                        DockManager.pinApp(root.app.id, DockManager.configuredDock);
                    else
                        DockManager.unpinApp(root.app.id, DockManager.configuredDock);
                }
            }
        }

        SettingsSection {
            title: qsTr("Launcher")

            ToggleRow {
                text: qsTr("Favorite")
                subtext: root.favouriteByRegex ? qsTr("Pinned by a pattern instead of this switch") : qsTr("Pin to the top of the launcher")
                enabled: !root.favouriteByRegex
                checked: root.app && Strings.testRegexList(GlobalConfig.launcher.favouriteApps, root.app.id)
                onToggled: {
                    const apps = GlobalConfig.launcher.favouriteApps;
                    GlobalConfig.launcher.favouriteApps = checked ? [...apps, root.app.id] : apps.filter(a => a !== root.app.id);
                }
            }

            ToggleRow {
                text: qsTr("Hidden")
                subtext: root.hiddenByRegex ? qsTr("Hidden by a pattern instead of this switch") : qsTr("Hide from the launcher")
                enabled: !root.hiddenByRegex
                checked: root.app && Strings.testRegexList(GlobalConfig.launcher.hiddenApps, root.app.id)
                onToggled: {
                    const apps = GlobalConfig.launcher.hiddenApps;
                    GlobalConfig.launcher.hiddenApps = checked ? [...apps, root.app.id] : apps.filter(a => a !== root.app.id);
                }
            }
        }

        SettingsSection {
            title: qsTr("Details")

            SettingsRow {
                label: qsTr("App ID")
                subtext: root.app?.id ?? ""
            }

            SettingsRow {
                label: qsTr("Command")
                subtext: (root.app?.command ?? []).join(" ")
            }
        }
    }
}
