pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> positionItems: [
        MenuItem {
            property string value: "bottom"

            text: qsTr("Bottom")
        },
        MenuItem {
            property string value: "top"

            text: qsTr("Top")
        },
        MenuItem {
            property string value: "left"

            text: qsTr("Left")
        },
        MenuItem {
            property string value: "right"

            text: qsTr("Right")
        }
    ]

    readonly property list<MenuItem> alignmentItems: [
        MenuItem {
            property string value: "center"

            text: qsTr("Center")
        },
        MenuItem {
            property string value: "start"

            text: qsTr("Start")
        },
        MenuItem {
            property string value: "end"

            text: qsTr("End")
        }
    ]

    title: qsTr("Dock panel settings")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            firstGroup: true
            title: qsTr("Position & Alignment")
            enabled: Config.dockPanel.enabled
            disabledReason: qsTr("Turn on Dock Panel to change these.")

            SelectRow {
                label: qsTr("Screen edge")
                subtext: qsTr("Position of the floating dock on the screen")
                menuItems: root.positionItems
                active: {
                    for (let i = 0; i < root.positionItems.length; i++) {
                        if (root.positionItems[i].value === Config.dockPanel.position)
                            return root.positionItems[i];
                    }
                    return root.positionItems[0];
                }
                fallbackIcon: "dock_to_bottom"
                onSelected: item => GlobalConfig.dockPanel.position = item.value
            }

            SelectRow {
                label: qsTr("Alignment")
                subtext: qsTr("Placement along the chosen screen edge")
                menuItems: root.alignmentItems
                active: {
                    for (let i = 0; i < root.alignmentItems.length; i++) {
                        if (root.alignmentItems[i].value === Config.dockPanel.alignment)
                            return root.alignmentItems[i];
                    }
                    return root.alignmentItems[0];
                }
                fallbackIcon: "align_horizontal_center"
                onSelected: item => GlobalConfig.dockPanel.alignment = item.value
            }
        }

        SettingsSection {
            title: qsTr("Behavior & Visibility")
            enabled: Config.dockPanel.enabled
            disabledReason: qsTr("Turn on Dock Panel to change these.")

            ToggleRow {
                text: qsTr("Always visible")
                subtext: qsTr("Keep the dock visible on screen at all times instead of auto-hiding")
                reset: ({ node: GlobalConfig.dockPanel, setting: "persistent" })
                checked: Config.dockPanel.persistent
                onToggled: GlobalConfig.dockPanel.persistent = checked
            }

            ToggleRow {
                text: qsTr("Intelligent auto-hide")
                subtext: qsTr("Only hide the dock when an open window overlaps its area")
                reset: ({ node: GlobalConfig.dockPanel, setting: "dodgeWindows" })
                checked: Config.dockPanel.dodgeWindows
                enabled: !Config.dockPanel.persistent
                opacity: enabled ? 1.0 : 0.5
                onToggled: GlobalConfig.dockPanel.dodgeWindows = checked
            }

            ToggleRow {
                text: qsTr("Dodge focused window only")
                subtext: qsTr("Only hide when the focused window overlaps the dock")
                reset: ({ node: GlobalConfig.dockPanel, setting: "dodgeFocusedOnly" })
                checked: Config.dockPanel.dodgeFocusedOnly
                enabled: !Config.dockPanel.persistent && Config.dockPanel.dodgeWindows
                opacity: enabled ? 1.0 : 0.5
                onToggled: GlobalConfig.dockPanel.dodgeFocusedOnly = checked
            }

            ToggleRow {
                text: qsTr("Reveal on mouse hover")
                subtext: qsTr("Show the auto-hidden dock when hovering over the screen edge")
                reset: ({ node: GlobalConfig.dockPanel, setting: "showOnHover" })
                checked: Config.dockPanel.showOnHover
                enabled: !Config.dockPanel.persistent
                opacity: enabled ? 1.0 : 0.5
                onToggled: GlobalConfig.dockPanel.showOnHover = checked
            }

            StepperRow {
                label: qsTr("Hover reveal delay")
                subtext: qsTr("Milliseconds to wait before revealing the hidden dock on mouse hover")
                reset: ({ node: GlobalConfig.dockPanel, setting: "autoHideDelay" })
                value: Config.dockPanel.autoHideDelay
                from: 0
                to: 1000
                stepSize: 50
                enabled: !Config.dockPanel.persistent && Config.dockPanel.showOnHover
                opacity: enabled ? 1.0 : 0.5
                onMoved: v => GlobalConfig.dockPanel.autoHideDelay = v
            }

            StepperRow {
                label: qsTr("Drag threshold")
                subtext: qsTr("Pixels dragged across the edge before the dock reveals or hides")
                reset: ({ node: GlobalConfig.dockPanel, setting: "dragThreshold" })
                value: Config.dockPanel.dragThreshold
                from: 0
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.dockPanel.dragThreshold = v
            }

            ToggleRow {
                text: qsTr("Reserve screen space")
                subtext: qsTr("Keep maximized windows out of the dock's area")
                reset: ({ node: GlobalConfig.dockPanel, setting: "reserveSpace" })
                checked: Config.dockPanel.reserveSpace
                onToggled: GlobalConfig.dockPanel.reserveSpace = checked
            }
        }

        SettingsSection {
            title: qsTr("Dimensions & Sizing")
            enabled: Config.dockPanel.enabled
            disabledReason: qsTr("Turn on Dock Panel to change these.")

            ToggleRow {
                text: qsTr("Island mode")
                subtext: qsTr("Detach the dock from screen edges into a floating island pill")
                reset: ({ node: GlobalConfig.dockPanel, setting: "islands" })
                checked: Config.dockPanel.islands
                onToggled: GlobalConfig.dockPanel.islands = checked
            }

            ToggleRow {
                text: qsTr("Fixed length")
                subtext: qsTr("Set a fixed panel length instead of sizing automatically to content")
                reset: ({ node: GlobalConfig.dockPanel, setting: "fixedLength" })
                checked: Config.dockPanel.fixedLength
                onToggled: GlobalConfig.dockPanel.fixedLength = checked
            }

            StepperRow {
                label: qsTr("Length percentage")
                subtext: qsTr("Length of the dock as a percentage of the screen edge")
                reset: ({ node: GlobalConfig.dockPanel, setting: "length" })
                value: Config.dockPanel.length
                from: 5
                to: 100
                stepSize: 5
                enabled: Config.dockPanel.fixedLength
                opacity: enabled ? 1.0 : 0.5
                onMoved: v => GlobalConfig.dockPanel.length = v
            }

            StepperRow {
                label: qsTr("Dock size")
                subtext: qsTr("Thickness of the dock")
                reset: ({ node: GlobalConfig.dockPanel, setting: "size" })
                value: Config.dockPanel.size
                from: 24
                to: 96
                stepSize: 2
                onMoved: v => GlobalConfig.dockPanel.size = v
            }

            StepperRow {
                label: qsTr("Floating distance")
                subtext: qsTr("Gap between the dock pill and the screen edge")
                reset: ({ node: GlobalConfig.dockPanel, setting: "floatingMargin" })
                value: Config.dockPanel.floatingMargin
                from: 0
                to: 48
                stepSize: 2
                onMoved: v => GlobalConfig.dockPanel.floatingMargin = v
            }

            StepperRow {
                label: qsTr("Inner padding")
                subtext: qsTr("Padding around icons inside the dock container")
                reset: ({ node: GlobalConfig.dockPanel, setting: "padding" })
                value: Config.dockPanel.padding
                from: 0
                to: 32
                stepSize: 2
                onMoved: v => GlobalConfig.dockPanel.padding = v
            }

            StepperRow {
                label: qsTr("Item spacing")
                subtext: qsTr("Distance between adjacent icons")
                reset: ({ node: GlobalConfig.dockPanel, setting: "spacing" })
                value: Config.dockPanel.spacing
                from: 2
                to: 24
                stepSize: 2
                onMoved: v => GlobalConfig.dockPanel.spacing = v
            }
        }
    }
}
