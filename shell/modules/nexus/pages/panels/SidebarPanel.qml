pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property list<MenuItem> openTabItems: [
        MenuItem { text: qsTr("Last used") },
        MenuItem { text: qsTr("Notifications") },
        MenuItem { text: qsTr("AI Assistant") },
        MenuItem { text: qsTr("News") }
    ]
    property list<string> openTabValues: ["last", "notifications", "ai", "news"]

    title: qsTr("Sidebar")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("General")

            ToggleRow {
                text: qsTr("Enabled")
                subtext: qsTr("Show the sidebar at the edge of the screen")
                reset: ({ node: GlobalConfig.sidebar, setting: "enabled" })
                checked: Config.sidebar.enabled
                onToggled: GlobalConfig.sidebar.enabled = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: Config.sidebar.enabled
                text: qsTr("Show on hover")
                subtext: qsTr("Reveal when the pointer reaches the screen edge")
                reset: ({ node: GlobalConfig.sidebar, setting: "showOnHover" })
                checked: Config.sidebar.showOnHover
                onToggled: GlobalConfig.sidebar.showOnHover = checked
            }

            StepperRow {
                Layout.fillWidth: true
                enabled: Config.sidebar.enabled && Config.sidebar.showOnHover
                opacity: enabled ? 1 : 0.5
                label: qsTr("Hover threshold")
                subtext: qsTr("Span of the screen edge that opens the sidebar")
                reset: ({ node: GlobalConfig.sidebar, setting: "minHoverThreshold" })
                value: Config.sidebar.minHoverThreshold
                from: 0
                to: 1080
                stepSize: 10
                onMoved: v => GlobalConfig.sidebar.minHoverThreshold = v
            }

            StepperRow {
                Layout.fillWidth: true
                enabled: Config.sidebar.enabled
                opacity: enabled ? 1 : 0.5
                label: qsTr("Drag threshold")
                subtext: qsTr("Pixels dragged before the sidebar opens")
                reset: ({ node: GlobalConfig.sidebar, setting: "dragThreshold" })
                value: Config.sidebar.dragThreshold
                from: 0
                to: 200
                stepSize: 5
                onMoved: v => GlobalConfig.sidebar.dragThreshold = v
            }

            StepperRow {
                Layout.fillWidth: true
                enabled: Config.sidebar.enabled
                opacity: enabled ? 1 : 0.5
                label: qsTr("Grab width")
                subtext: qsTr("Pixels of screen edge reserved for grabbing the sidebar")
                reset: ({ node: GlobalConfig.sidebar, setting: "grabWidth" })
                value: Config.sidebar.grabWidth
                from: 1
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.sidebar.grabWidth = v
            }
        }

        SettingsSection {
            title: qsTr("Sidebar Tabs")
            enabled: Config.sidebar.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            SelectRow {
                label: qsTr("Open on")
                subtext: qsTr("Tab shown when the sidebar opens")
                menuItems: root.openTabItems
                active: {
                    const idx = root.openTabValues.indexOf(Config.sidebar.defaultTab);
                    return idx >= 0 ? root.openTabItems[idx] : root.openTabItems[0];
                }
                fallbackIcon: "tab"
                onSelected: item => GlobalConfig.sidebar.defaultTab = root.openTabValues[root.openTabItems.indexOf(item)]
            }
        }
    }
}
