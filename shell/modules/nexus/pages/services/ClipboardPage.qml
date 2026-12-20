pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.bar
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> targetItems: [
        MenuItem {
            property string value: "bar"

            text: qsTr("Bar popout")
        },
        MenuItem {
            property string value: "launcher"

            text: qsTr("Launcher")
        }
    ]

    title: qsTr("Clipboard")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Behavior")

            SelectRow {
                label: qsTr("Default clipboard")
                subtext: qsTr("Which clipboard panel Meta+V opens")
                active: root.targetItems.find(item => item.value === (GlobalConfig.utilities.clipboardTarget ?? "bar")) ?? root.targetItems[0]
                menuItems: root.targetItems
                onSelected: item => GlobalConfig.utilities.clipboardTarget = item.value
            }

            ToggleRow {
                text: qsTr("Bar status icon")
                subtext: qsTr("Show the clipboard icon in the bar status pill")
                checked: BarPlacements.placementOf("statusIcon:clipboard") !== "off"
                onToggled: BarPlacements.setShown("statusIcon:clipboard", checked)
            }

            StepperRow {
                label: qsTr("Max clipboard entries")
                subtext: qsTr("Number of copied items kept in history")
                reset: ({ node: GlobalConfig.launcher, setting: "clipboardMaxEntries" })
                value: Config.launcher.clipboardMaxEntries
                from: 1
                to: 2048
                stepSize: 1
                onMoved: v => GlobalConfig.launcher.clipboardMaxEntries = v
            }

            ToggleRow {
                text: qsTr("Confirm clear")
                subtext: qsTr("Ask before clearing the clipboard history")
                reset: ({ node: GlobalConfig.launcher, setting: "confirmClearClipboard" })
                checked: GlobalConfig.launcher.confirmClearClipboard
                onToggled: GlobalConfig.launcher.confirmClearClipboard = checked
            }
        }
    }
}
