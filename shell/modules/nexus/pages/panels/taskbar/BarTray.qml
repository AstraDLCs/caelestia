pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.bar
import qs.modules.bar.components
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var placementRows: BarPlacements.iconRows
    readonly property var statusRows: root.placementRows.filter(row => row.kind === "statusIcon")
    readonly property var barIconRows: root.placementRows.filter(row => row.kind !== "trayItem" && row.kind !== "statusIcon")
    readonly property int onBarCount: TrayRegistry.entries.filter(entry => entry.state === "visible" || (!Config.bar.tray.compact && entry.state === "collapsed")).length + root.placementRows.filter(row => row.kind !== "trayItem" && (row.state === "visible" || (!Config.bar.tray.compact && row.state === "collapsed"))).length
    readonly property int boxCount: Config.bar.tray.compact ? TrayRegistry.entries.filter(entry => entry.state === "collapsed").length + root.placementRows.filter(row => row.kind !== "trayItem" && row.state === "collapsed").length : 0
    readonly property int hiddenCount: TrayRegistry.entries.filter(entry => entry.state === "hidden").length + root.placementRows.filter(row => row.kind !== "trayItem" && row.state === "hidden").length

    property Component placementIcon: Component {
        MaterialIcon {
            property var modelData: null
            property int itemIndex: 0

            text: modelData?.icon ?? "widgets"
            color: Colours.palette.m3onSurfaceVariant
            fontStyle: Tokens.font.icon.medium
            opacity: modelData?.running === false ? 0.5 : 1
        }
    }

    property Component placementControl: Component {
        RowLayout {
            id: placementStateRow

            property var modelData: ({})
            property int itemIndex: 0
            property bool isLast: false

            spacing: Tokens.spacing.extraSmall

            TrayStateButton {
                trayKey: ""
                entryId: placementStateRow.modelData.id ?? ""
                allowForget: false
                menuOnTop: placementStateRow.isLast
            }
        }
    }

    title: qsTr("Tray")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Appearance")
            description: qsTr("Choose how the tray sits on the bar and how its icons look.")

            SelectRow {
                label: qsTr("Tray style")
                subtext: qsTr("Choose between the overflow box and expanding inline on the bar")
                enabled: Config.bar.tray.compact
                opacity: enabled ? 1.0 : 0.5
                active: menuItems.find(item => item.value === Config.bar.tray.style) ?? menuItems[0]
                reset: ({ node: GlobalConfig.bar.tray, setting: "style" })
                menuItems: [
                    MenuItem {
                        text: qsTr("Modern")
                        icon: "grid_view"
                        value: "box"
                    },
                    MenuItem {
                        text: qsTr("Expand on bar")
                        icon: "unfold_more"
                        value: "inline"
                    }
                ]
                onSelected: item => {
                    GlobalConfig.bar.tray.style = item.value;
                }
            }

            ToggleRow {
                text: qsTr("Collapse extra icons into the box")
                subtext: qsTr("Icons marked In box wait in the tray box. When off, every shown icon stays on the bar.")
                reset: ({ node: GlobalConfig.bar.tray, setting: "compact" })
                checked: Config.bar.tray.compact
                onToggled: GlobalConfig.bar.tray.compact = checked
            }

            ToggleRow {
                text: qsTr("Background")
                subtext: qsTr("Draw a pill behind the tray box and its icons")
                reset: ({ node: GlobalConfig.bar.tray, setting: "background" })
                checked: Config.bar.tray.background
                onToggled: GlobalConfig.bar.tray.background = checked
            }

            ToggleRow {
                text: qsTr("Recolor icons")
                reset: ({ node: GlobalConfig.bar.tray, setting: "recolour" })
                checked: Config.bar.tray.recolour
                onToggled: GlobalConfig.bar.tray.recolour = checked
            }

            ToggleRow {
                text: qsTr("Popout on hover")
                subtext: enabled ? qsTr("Show the tray overflow popout when hovering the arrow") : qsTr("Only available with the Modern tray style")
                enabled: Config.bar.tray.compact && Config.bar.tray.style === "box"
                reset: ({ node: GlobalConfig.bar.popouts, setting: "tray" })
                checked: Config.bar.popouts.tray
                onToggled: GlobalConfig.bar.popouts.tray = checked
            }
        }

        SettingsSection {
            title: qsTr("Icon placement")
            description: qsTr("On bar shows the icon next to the tray. In box keeps it in the tray's overflow. Hidden removes it from the bar and box.")

            action: SectionAction {
                visible: BarPlacements.trayIconsDirty
                text: qsTr("Reset placement")
                onClicked: BarPlacements.resetTrayIcons()
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                Layout.bottomMargin: Tokens.spacing.small
                visible: icons.count > 0 || statusIcons.count > 0
                text: qsTr("%1 on bar · %2 in box · %3 hidden").arg(root.onBarCount).arg(root.boxCount).arg(root.hiddenCount)
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                visible: icons.count > 0
                text: qsTr("Tray applications")
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.medium
            }

            ListEditor {
                id: icons

                function labelFor(item: var): string {
                    return item.title;
                }

                function subtextFor(item: var): string {
                    return item.running ? qsTr("Running") : qsTr("Not running");
                }

                function iconFor(item: var): string {
                    return Icons.getTrayIcon(item.key, item.icon);
                }

                z: 1
                values: TrayRegistry.entries
                allowRemove: false
                allowToggle: false
                trailingComponent: stateControl

                onItemMoved: (from, to) => BarPlacements.moveTray(from, to)

                Component {
                    id: stateControl

                    RowLayout {
                        id: stateRow

                        property var modelData: ({})
                        property int itemIndex: 0
                        property bool isLast: false

                        spacing: Tokens.spacing.extraSmall

                        IconButton {
                            icon: "keyboard_arrow_up"
                            type: IconButton.Text
                            font: Tokens.font.icon.small
                            label.fill: 0
                            enabled: stateRow.itemIndex > 0
                            accessibleName: qsTr("Move up")
                            onClicked: BarPlacements.moveTrayIcon(stateRow.modelData.key, -1)
                        }

                        IconButton {
                            icon: "keyboard_arrow_down"
                            type: IconButton.Text
                            font: Tokens.font.icon.small
                            label.fill: 0
                            enabled: !stateRow.isLast
                            accessibleName: qsTr("Move down")
                            onClicked: BarPlacements.moveTrayIcon(stateRow.modelData.key, 1)
                        }

                        TrayStateButton {
                            trayKey: stateRow.modelData.key ?? ""
                            menuOnTop: stateRow.isLast
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                visible: icons.count === 0
                text: qsTr("No tray icons have been seen yet.")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                visible: icons.count > 1
                text: qsTr("Drag a row, or use the arrows, to change the order")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                Layout.topMargin: Tokens.spacing.small
                visible: barIcons.count > 0
                text: qsTr("Bar icons")
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.medium
            }

            ListEditor {
                id: barIcons

                function labelFor(item: var): string {
                    return item.title;
                }

                function subtextFor(item: var): string {
                    return item.running ? qsTr("Bar icon") : qsTr("Bar icon · not active");
                }

                values: root.barIconRows
                allowRemove: false
                allowToggle: false
                allowReorder: false
                leadingComponent: root.placementIcon
                trailingComponent: root.placementControl
            }

            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.small
                Layout.topMargin: Tokens.spacing.small
                visible: statusIcons.count > 0
                text: qsTr("Status icons")
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.medium
            }

            ListEditor {
                id: statusIcons

                function labelFor(item: var): string {
                    return item.title;
                }

                function subtextFor(item: var): string {
                    return item.running ? qsTr("Status icon") : qsTr("Status icon · not active");
                }

                values: root.statusRows
                allowRemove: false
                allowToggle: false
                allowReorder: false
                leadingComponent: root.placementIcon
                trailingComponent: root.placementControl
            }
        }
    }
}
