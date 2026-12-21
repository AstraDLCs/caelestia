pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.bar
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> indicatorStyleItems: DockSharedSettings.indicatorStyleItems

    readonly property list<MenuItem> launchingStyleItems: DockSharedSettings.launchingStyleItems

    readonly property list<MenuItem> windowGroupingItems: DockSharedSettings.windowGroupingItems

    readonly property var dockTabs: [
        { id: "panel", label: qsTr("Panel"), icon: "dock_to_bottom", config: Config.dockPanel, globalConfig: GlobalConfig.dockPanel },
        { id: "bar", label: qsTr("Bar"), icon: "toolbar", config: Config.bar.dock, globalConfig: GlobalConfig.bar.dock }
    ]

    title: qsTr("Dock")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            spacing: Tokens.spacing.medium

            ToggleCard {
                icon: "dock_to_bottom"
                title: qsTr("Dock Panel")
                subtitle: qsTr("Independent floating dock panel")
                active: Config.dockPanel.enabled
                onToggled: GlobalConfig.dockPanel.enabled = !Config.dockPanel.enabled

                IconButton {
                    id: panelSettingsBtn

                    Layout.alignment: Qt.AlignVCenter
                    icon: "settings"
                    type: IconButton.Tonal
                    onClicked: root.nState.openSubPage("dockPanelSettings")

                    Tooltip {
                        target: panelSettingsBtn
                        text: qsTr("Dock panel settings")
                    }
                }
            }

            ToggleCard {
                icon: "toolbar"
                title: qsTr("Bar Dock")
                subtitle: qsTr("Embedded dock inside the taskbar")
                active: BarPlacements.placementOf("dock") !== "off"
                onToggled: BarPlacements.setShown("dock", BarPlacements.placementOf("dock") === "off")

                IconButton {
                    id: barBgBtn

                    Layout.alignment: Qt.AlignVCenter
                    icon: "format_color_fill"
                    type: IconButton.Tonal
                    isToggle: true
                    checked: Config.bar.dock.background
                    onClicked: GlobalConfig.bar.dock.background = !Config.bar.dock.background

                    Tooltip {
                        target: barBgBtn
                        text: qsTr("Bar dock background")
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Shared Settings")

            MultiTabRow {
                id: windowMgmtRow

                icon: "grid_view"
                label: qsTr("Window Management")
                subtext: qsTr("Grouping, workspace filtering, and hover previews")
                tabs: root.dockTabs
                showReset: true
                resetTooltip: windowMgmtRow.paired ? qsTr("Reset Panel and Bar settings") : qsTr("Reset %1 settings").arg(windowMgmtRow.activeTabLabel)
                resetProperties: ["windowGrouping", "currentDesktopOnly", "allMonitors", "previewOnHover", "previewOnDesktop"]
                headerActions: DockPairButton {
                    row: windowMgmtRow
                    onSyncRequested: fromTab => {
                        const src = fromTab === "bar" ? GlobalConfig.bar.dock : GlobalConfig.dockPanel;
                        const dst = fromTab === "bar" ? GlobalConfig.dockPanel : GlobalConfig.bar.dock;
                        dst.windowGrouping = src.windowGrouping;
                        dst.currentDesktopOnly = src.currentDesktopOnly;
                        dst.allMonitors = src.allMonitors;
                        dst.previewOnHover = src.previewOnHover;
                        dst.previewOnDesktop = src.previewOnDesktop;
                    }
                }

                SelectRow {
                    Layout.fillWidth: true
                    label: qsTr("Window grouping")
                    active: windowMgmtRow.activeConfig.windowGrouping === DockWindowGrouping.Ungrouped ? root.windowGroupingItems[2] : windowMgmtRow.activeConfig.windowGrouping === DockWindowGrouping.PinnedFirst ? root.windowGroupingItems[1] : root.windowGroupingItems[0]
                    menuItems: root.windowGroupingItems
                    fallbackIcon: "grid_view"
                    onSelected: item => windowMgmtRow.setSetting("windowGrouping", item.value)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Filter by current desktop")
                    reset: windowMgmtRow.resetFor("currentDesktopOnly")
                    checked: windowMgmtRow.activeConfig.currentDesktopOnly
                    onToggled: windowMgmtRow.setSetting("currentDesktopOnly", checked)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Show apps from all monitors")
                    reset: windowMgmtRow.resetFor("allMonitors")
                    checked: windowMgmtRow.activeConfig.allMonitors
                    onToggled: windowMgmtRow.setSetting("allMonitors", checked)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Preview on hover")
                    reset: windowMgmtRow.resetFor("previewOnHover")
                    checked: windowMgmtRow.activeConfig.previewOnHover
                    onToggled: windowMgmtRow.setSetting("previewOnHover", checked)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Preview window on desktop")
                    reset: windowMgmtRow.resetFor("previewOnDesktop")
                    checked: windowMgmtRow.activeConfig.previewOnDesktop
                    onToggled: windowMgmtRow.setSetting("previewOnDesktop", checked)
                }
            }

            MultiTabRow {
                id: iconsRow

                icon: "apps"
                label: qsTr("Icons & Launcher")
                subtext: qsTr("Icon sizing and launcher button")
                tabs: root.dockTabs
                showReset: true
                resetTooltip: iconsRow.paired ? qsTr("Reset Panel and Bar settings") : qsTr("Reset %1 settings").arg(iconsRow.activeTabLabel)
                resetProperties: ["iconSize", { panel: "showLauncherIcon", bar: "showLauncher" }]
                headerActions: DockPairButton {
                    row: iconsRow
                    onSyncRequested: fromTab => {
                        const src = fromTab === "bar" ? GlobalConfig.bar.dock : GlobalConfig.dockPanel;
                        const dst = fromTab === "bar" ? GlobalConfig.dockPanel : GlobalConfig.bar.dock;
                        dst.iconSize = src.iconSize;
                        if (fromTab === "bar")
                            dst.showLauncherIcon = src.showLauncher;
                        else
                            dst.showLauncher = src.showLauncherIcon;
                    }
                }

                StepperRow {
                    Layout.fillWidth: true
                    label: qsTr("Icon size")
                    reset: iconsRow.resetFor("iconSize")
                    value: iconsRow.activeConfig.iconSize
                    from: 12
                    to: 72
                    stepSize: 2
                    onMoved: v => iconsRow.setSetting("iconSize", v)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Show app launcher icon")
                    reset: iconsRow.resetFor({ panel: "showLauncherIcon", bar: "showLauncher" })
                    checked: iconsRow.activeTab === "bar" ? iconsRow.activeConfig.showLauncher : iconsRow.activeConfig.showLauncherIcon
                    onToggled: iconsRow.setSetting({ panel: "showLauncherIcon", bar: "showLauncher" }, checked)
                }
            }

            MultiTabRow {
                id: appearanceRow

                icon: "auto_awesome"
                label: qsTr("Appearance & Magnification")
                subtext: qsTr("Magnification, indicators, badges, and theme coloring")
                tabs: root.dockTabs
                showReset: true
                resetTooltip: appearanceRow.paired ? qsTr("Reset Panel and Bar settings") : qsTr("Reset %1 settings").arg(appearanceRow.activeTabLabel)
                resetProperties: ["magnification", "maxMagnification", "launchingStyle", "indicatorStyle", "showBadges", "recolourIcons"]
                headerActions: DockPairButton {
                    row: appearanceRow
                    onSyncRequested: fromTab => {
                        const src = fromTab === "bar" ? GlobalConfig.bar.dock : GlobalConfig.dockPanel;
                        const dst = fromTab === "bar" ? GlobalConfig.dockPanel : GlobalConfig.bar.dock;
                        dst.magnification = src.magnification;
                        dst.maxMagnification = src.maxMagnification;
                        dst.launchingStyle = src.launchingStyle;
                        dst.indicatorStyle = src.indicatorStyle;
                        dst.showBadges = src.showBadges;
                        dst.recolourIcons = src.recolourIcons;
                    }
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Icon magnification on hover")
                    reset: appearanceRow.resetFor("magnification")
                    checked: appearanceRow.activeConfig.magnification
                    onToggled: appearanceRow.setSetting("magnification", checked)
                }

                StepperRow {
                    Layout.fillWidth: true
                    label: qsTr("Maximum magnification")
                    reset: appearanceRow.resetFor("maxMagnification")
                    value: appearanceRow.activeConfig.maxMagnification
                    from: 1.1
                    to: 1.8
                    stepSize: 0.05
                    enabled: appearanceRow.activeConfig.magnification
                    opacity: enabled ? 1.0 : 0.5
                    onMoved: v => appearanceRow.setSetting("maxMagnification", v)
                }

                SelectRow {
                    Layout.fillWidth: true
                    label: qsTr("Launch animation style")
                    menuItems: root.launchingStyleItems
                    active: {
                        for (let i = 0; i < root.launchingStyleItems.length; i++) {
                            if (root.launchingStyleItems[i].value === (appearanceRow.activeConfig.launchingStyle || "circle"))
                                return root.launchingStyleItems[i];
                        }
                        return root.launchingStyleItems[0];
                    }
                    fallbackIcon: "motion_photos_on"
                    onSelected: item => appearanceRow.setSetting("launchingStyle", item.value)
                }

                SelectRow {
                    Layout.fillWidth: true
                    label: qsTr("Running indicator style")
                    menuItems: root.indicatorStyleItems
                    active: {
                        for (let i = 0; i < root.indicatorStyleItems.length; i++) {
                            if (root.indicatorStyleItems[i].value === (appearanceRow.activeConfig.indicatorStyle || "pill"))
                                return root.indicatorStyleItems[i];
                        }
                        return root.indicatorStyleItems[0];
                    }
                    fallbackIcon: "more_horiz"
                    onSelected: item => appearanceRow.setSetting("indicatorStyle", item.value)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Show unread badges")
                    reset: appearanceRow.resetFor("showBadges")
                    checked: appearanceRow.activeConfig.showBadges
                    onToggled: appearanceRow.setSetting("showBadges", checked)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    text: qsTr("Recolor icons")
                    reset: appearanceRow.resetFor("recolourIcons")
                    checked: appearanceRow.activeConfig.recolourIcons
                    onToggled: appearanceRow.setSetting("recolourIcons", checked)
                }
            }

            MultiTabRow {
                id: labelsRow

                icon: "label"
                label: qsTr("Labels")
                subtext: qsTr("Display text label next to each dock application icon")
                tabs: root.dockTabs
                showReset: true
                resetTooltip: labelsRow.paired ? qsTr("Reset Panel and Bar settings") : qsTr("Reset %1 settings").arg(labelsRow.activeTabLabel)
                resetProperties: ["labelMode", "labelOpenedOnly", "labelSize", "fixedLabelWidth", "labelWidth", "maxLabelWidth"]
                headerActions: DockPairButton {
                    row: labelsRow
                    onSyncRequested: fromTab => {
                        const src = fromTab === "bar" ? GlobalConfig.bar.dock : GlobalConfig.dockPanel;
                        const dst = fromTab === "bar" ? GlobalConfig.dockPanel : GlobalConfig.bar.dock;
                        dst.labelMode = src.labelMode;
                        dst.labelOpenedOnly = src.labelOpenedOnly;
                        dst.labelSize = src.labelSize;
                        dst.fixedLabelWidth = src.fixedLabelWidth;
                        dst.labelWidth = src.labelWidth;
                        dst.maxLabelWidth = src.maxLabelWidth;
                    }
                }

                SelectRow {
                    Layout.fillWidth: true
                    label: qsTr("Show labels")
                    menuItems: DockSharedSettings.labelModeItems
                    active: {
                        for (let i = 0; i < DockSharedSettings.labelModeItems.length; i++) {
                            if (DockSharedSettings.labelModeItems[i].value === labelsRow.activeConfig.labelMode)
                                return DockSharedSettings.labelModeItems[i];
                        }
                        return DockSharedSettings.labelModeItems[0];
                    }
                    fallbackIcon: "label"
                    onSelected: item => labelsRow.setSetting("labelMode", item.value)
                }

                ToggleRow {
                    Layout.fillWidth: true
                    enabled: labelsRow.activeConfig.labelMode !== "none"
                    opacity: enabled ? 1.0 : 0.5
                    text: qsTr("Only show label for opened apps")
                    reset: labelsRow.resetFor("labelOpenedOnly")
                    checked: labelsRow.activeConfig.labelOpenedOnly
                    onToggled: labelsRow.setSetting("labelOpenedOnly", checked)
                }

                StepperRow {
                    Layout.fillWidth: true
                    visible: labelsRow.activeConfig.labelMode !== "none"
                    label: qsTr("Label size")
                    reset: labelsRow.resetFor("labelSize")
                    value: labelsRow.activeConfig.labelSize
                    from: 8
                    to: 32
                    stepSize: 1
                    onMoved: v => labelsRow.setSetting("labelSize", Math.round(v))
                }

                ToggleRow {
                    Layout.fillWidth: true
                    enabled: labelsRow.activeConfig.labelMode !== "none"
                    opacity: enabled ? 1.0 : 0.5
                    text: qsTr("Fixed label width")
                    reset: labelsRow.resetFor("fixedLabelWidth")
                    checked: labelsRow.activeConfig.fixedLabelWidth
                    onToggled: labelsRow.setSetting("fixedLabelWidth", checked)
                }

                StepperRow {
                    Layout.fillWidth: true
                    visible: labelsRow.activeConfig.labelMode !== "none" && labelsRow.activeConfig.fixedLabelWidth
                    label: qsTr("Label width")
                    reset: labelsRow.resetFor("labelWidth")
                    value: labelsRow.activeConfig.labelWidth
                    from: 40
                    to: 300
                    stepSize: 10
                    onMoved: v => labelsRow.setSetting("labelWidth", Math.round(v))
                }

                StepperRow {
                    Layout.fillWidth: true
                    visible: labelsRow.activeConfig.labelMode !== "none" && !labelsRow.activeConfig.fixedLabelWidth
                    label: qsTr("Maximum label width")
                    reset: labelsRow.resetFor("maxLabelWidth")
                    value: labelsRow.activeConfig.maxLabelWidth
                    from: 40
                    to: 400
                    stepSize: 10
                    onMoved: v => labelsRow.setSetting("maxLabelWidth", Math.round(v))
                }
            }

            ToggleRow {
                text: qsTr("Sync pinned apps")
                subtext: qsTr("Share the same pinned applications list between Dock Panel and Bar Dock")
                reset: ({ node: GlobalConfig.dockPanel, setting: "syncPinnedApps" })
                checked: Config.dockPanel.syncPinnedApps
                onToggled: GlobalConfig.dockPanel.syncPinnedApps = checked
            }
        }
    }

    component DockPairButton: IconButton {
        id: pairBtn

        required property MultiTabRow row

        signal syncRequested(string fromTab)

        type: row.isActionFocused(pairBtn) ? IconButton.Tonal : IconButton.Text
        isToggle: true
        checked: row.paired
        icon: row.paired ? "link" : "link_off"
        font: Tokens.font.icon.medium
        padding: Tokens.padding.extraSmall
        onClicked: {
            row.paired = !row.paired;
            if (row.paired)
                syncRequested(row.activeTab);
        }

        Tooltip {
            target: pairBtn
            text: pairBtn.row.paired ? qsTr("Unlink Panel and Bar settings") : qsTr("Link Panel and Bar settings")
        }
    }
}
