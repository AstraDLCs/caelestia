pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property string switcherKeybind: KeybindsModel.getKey("windowSwitcher")
    property string switcherReverseKeybind: KeybindsModel.getKey("windowSwitcherReverse")
    property string currentAppKeybind: KeybindsModel.getKey("windowSwitcherCurrentApp")
    property string applicationsKeybind: KeybindsModel.getKey("windowSwitcherApplications")
    readonly property bool isSwitcherOverridden: root.switcherKeybind !== "Alt+Tab"
    readonly property bool isSwitcherReverseOverridden: root.switcherReverseKeybind !== "Alt+Shift+Tab"

    readonly property list<MenuItem> layoutItems: [
        MenuItem {
            property int value: TabSwitchLayout.Caelestia

            text: qsTr("Carousel")
        },
        MenuItem {
            property int value: TabSwitchLayout.Grid

            text: qsTr("Grid")
        },
        MenuItem {
            property int value: TabSwitchLayout.Icons

            text: qsTr("Icons")
        }
    ]

    readonly property list<MenuItem> sortItems: [
        MenuItem {
            property string value: "recent"

            text: qsTr("Most recently focused")
        },
        MenuItem {
            property string value: "app"

            text: qsTr("Application name")
        },
        MenuItem {
            property string value: "title"

            text: qsTr("Window title")
        },
        MenuItem {
            property string value: "oldest"

            text: qsTr("Oldest window first")
        }
    ]

    readonly property list<MenuItem> placementItems: [
        MenuItem {
            property string value: "pointer"

            text: qsTr("Screen under the pointer")
        },
        MenuItem {
            property string value: "active"

            text: qsTr("Focused window screen")
        },
        MenuItem {
            property string value: "named"

            text: qsTr("Named screen")
        }
    ]

    readonly property list<MenuItem> titleItems: [
        MenuItem {
            property string value: "layout"

            text: qsTr("Follow the layout")
        },
        MenuItem {
            property string value: "always"

            text: qsTr("Always")
        },
        MenuItem {
            property string value: "selected"

            text: qsTr("Selected window")
        },
        MenuItem {
            property string value: "never"

            text: qsTr("Hidden")
        }
    ]

    readonly property list<MenuItem> controlItems: [
        MenuItem {
            property string value: "hover"

            text: qsTr("On hover")
        },
        MenuItem {
            property string value: "selected"

            text: qsTr("Selected window")
        },
        MenuItem {
            property string value: "always"

            text: qsTr("Always")
        },
        MenuItem {
            property string value: "never"

            text: qsTr("Hidden")
        }
    ]

    function openCaptureDialog(name: string, currentKey: string, targetItem: var): void {
        dialogLoader.active = true;
        dialogLoader.item.shortcutName = name;
        dialogLoader.item.currentKey = currentKey;
        dialogLoader.item.targetItem = targetItem;
        dialogLoader.item.open();
    }

    title: qsTr("Window Switcher")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Connections {
            function onKeybindsChanged(): void {
                root.switcherKeybind = KeybindsModel.getKey("windowSwitcher");
                root.switcherReverseKeybind = KeybindsModel.getKey("windowSwitcherReverse");
                root.currentAppKeybind = KeybindsModel.getKey("windowSwitcherCurrentApp");
                root.applicationsKeybind = KeybindsModel.getKey("windowSwitcherApplications");
            }

            target: KeybindsModel
        }

        Loader {
            id: dialogLoader

            active: false
            sourceComponent: KeyCaptureDialog {
                onConfirm: (name, newKey) => {
                    KeybindsModel.setKey(name, newKey);
                }
                onClear: (name) => {
                    KeybindsModel.setKey(name, "");
                }
                onUnblocked: {
                    dialogLoader.active = false;
                }
            }
        }

        SettingsSection {
            title: qsTr("General")

            ToggleRow {
                text: qsTr("Window switcher")
                subtext: qsTr("Use Caelestia's window switcher for Alt+Tab")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "enabled" })
                checked: Config.tabSwitch.enabled
                onToggled: {
                    GlobalConfig.tabSwitch.enabled = checked;
                    GlobalConfig.save();
                }
            }

            ShortcutRow {
                visible: Config.tabSwitch.enabled
                actionName: "windowSwitcher"
                label: qsTr("Forward")
                keybind: root.switcherKeybind
                isOverridden: root.isSwitcherOverridden
                isShell: true
                onAddClicked: target => root.openCaptureDialog("windowSwitcher", root.switcherKeybind, target)
                onKeybindEdited: newKey => KeybindsModel.setKey("windowSwitcher", newKey)
                onResetClicked: KeybindsModel.resetKey("windowSwitcher")
            }

            ShortcutRow {
                visible: Config.tabSwitch.enabled
                actionName: "windowSwitcherReverse"
                label: qsTr("Backward")
                keybind: root.switcherReverseKeybind
                isOverridden: root.isSwitcherReverseOverridden
                isShell: true
                onAddClicked: target => root.openCaptureDialog("windowSwitcherReverse", root.switcherReverseKeybind, target)
                onKeybindEdited: newKey => KeybindsModel.setKey("windowSwitcherReverse", newKey)
                onResetClicked: KeybindsModel.resetKey("windowSwitcherReverse")
            }

            ShortcutRow {
                visible: Config.tabSwitch.enabled
                actionName: "windowSwitcherCurrentApp"
                label: qsTr("Current application")
                keybind: root.currentAppKeybind
                isOverridden: keybind !== ""
                isShell: true
                onAddClicked: target => root.openCaptureDialog("windowSwitcherCurrentApp", root.currentAppKeybind, target)
                onKeybindEdited: newKey => KeybindsModel.setKey("windowSwitcherCurrentApp", newKey)
                onResetClicked: KeybindsModel.resetKey("windowSwitcherCurrentApp")
            }

            ShortcutRow {
                visible: Config.tabSwitch.enabled
                actionName: "windowSwitcherApplications"
                label: qsTr("Applications only")
                keybind: root.applicationsKeybind
                isOverridden: keybind !== ""
                isShell: true
                onAddClicked: target => root.openCaptureDialog("windowSwitcherApplications", root.applicationsKeybind, target)
                onKeybindEdited: newKey => KeybindsModel.setKey("windowSwitcherApplications", newKey)
                onResetClicked: KeybindsModel.resetKey("windowSwitcherApplications")
            }
        }

        SettingsSection {
            title: qsTr("Selection")
            enabled: Config.tabSwitch.enabled
            disabledReason: qsTr("Turn on Window switcher above to change these.")

            ToggleRow {
                text: qsTr("Switch when the shortcut is released")
                subtext: qsTr("Turn off to keep the switcher open until you press Enter or click a window.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "activateOnRelease" })
                checked: Config.tabSwitch.activateOnRelease
                onToggled: GlobalConfig.tabSwitch.activateOnRelease = checked
            }

            ToggleRow {
                text: qsTr("Start on the next window")
                subtext: qsTr("Skip the current window when possible.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "startOnSecond" })
                checked: Config.tabSwitch.startOnSecond
                onToggled: GlobalConfig.tabSwitch.startOnSecond = checked
            }

            StepperRow {
                label: qsTr("Delay in milliseconds")
                subtext: qsTr("A quick tap can switch windows before the panel opens.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "revealDelay" })
                from: 0
                to: 750
                stepSize: 25
                value: Config.tabSwitch.revealDelay
                onMoved: value => GlobalConfig.tabSwitch.revealDelay = Math.round(value)
            }

            ToggleRow {
                text: qsTr("Selection on hover")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "hoverSelect" })
                checked: Config.tabSwitch.hoverSelect
                onToggled: GlobalConfig.tabSwitch.hoverSelect = checked
            }

            ToggleRow {
                text: qsTr("H, J, K, and L navigation")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "vimNavigation" })
                checked: Config.tabSwitch.vimNavigation
                onToggled: GlobalConfig.tabSwitch.vimNavigation = checked
            }

            ToggleRow {
                text: qsTr("Enable window search")
                subtext: qsTr("Type to search, or press Ctrl+F to open search.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "searchEnabled" })
                checked: Config.tabSwitch.searchEnabled
                onToggled: GlobalConfig.tabSwitch.searchEnabled = checked
            }

            ToggleRow {
                enabled: Config.tabSwitch.searchEnabled
                opacity: enabled ? 1 : 0.5
                text: qsTr("Show search when opening")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "searchOnOpen" })
                checked: Config.tabSwitch.searchOnOpen
                onToggled: GlobalConfig.tabSwitch.searchOnOpen = checked
            }

            ToggleRow {
                text: qsTr("Preview window on desktop")
                subtext: qsTr("Highlight and show the window itself on the workspace while cycling Alt+Tab")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "previewOnDesktop" })
                checked: Config.tabSwitch.previewOnDesktop
                onToggled: {
                    GlobalConfig.tabSwitch.previewOnDesktop = checked;
                    GlobalConfig.save();
                    Quickshell.execDetached(["bash", "-c", `
                        kwriteconfig6 --file kwinrc --group "TabBox" --key "HighlightWindows" "${checked ? "true" : "false"}"
                        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
                    `]);
                }
            }
        }

        SettingsSection {
            title: qsTr("Windows")
            enabled: Config.tabSwitch.enabled
            disabledReason: qsTr("Turn on Window switcher above to change these.")

            SelectRow {
                label: qsTr("Window order")
                active: root.sortItems.find(item => item.value === Config.tabSwitch.order) ?? root.sortItems[0]
                menuItems: root.sortItems
                onSelected: item => GlobalConfig.tabSwitch.order = item.value
            }

            ToggleRow {
                text: qsTr("Show one entry per application")
                subtext: qsTr("Each entry switches to the most recently focused matching window.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "groupByApp" })
                checked: Config.tabSwitch.groupByApp
                onToggled: GlobalConfig.tabSwitch.groupByApp = checked
            }

            ToggleRow {
                text: qsTr("Filter by current desktop")
                subtext: qsTr("Only show windows belonging to the active virtual desktop")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "currentDesktopOnly" })
                checked: Config.tabSwitch.currentDesktopOnly
                onToggled: {
                    GlobalConfig.tabSwitch.currentDesktopOnly = checked;
                    GlobalConfig.save();
                    Quickshell.execDetached(["bash", "-c", `
                        kwriteconfig6 --file kwinrc --group "TabBox" --key "DesktopMode" "${checked ? "1" : "0"}"
                        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
                    `]);
                }
            }

            ToggleRow {
                text: qsTr("Show windows from all screens")
                subtext: qsTr("Include windows from all connected monitors")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "allScreens" })
                checked: Config.tabSwitch.allScreens
                onToggled: {
                    GlobalConfig.tabSwitch.allScreens = checked;
                    GlobalConfig.save();
                    Quickshell.execDetached(["bash", "-c", `
                        kwriteconfig6 --file kwinrc --group "TabBox" --key "MultiScreenMode" "${checked ? "0" : "1"}"
                        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
                    `]);
                }
            }

            ToggleRow {
                text: qsTr("Show minimized windows")
                subtext: qsTr("Include minimized windows in the window switcher")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "showMinimized" })
                checked: Config.tabSwitch.showMinimized
                onToggled: {
                    GlobalConfig.tabSwitch.showMinimized = checked;
                    GlobalConfig.save();
                    Quickshell.execDetached(["bash", "-c", `
                        kwriteconfig6 --file kwinrc --group "TabBox" --key "MinMode" "${checked ? "0" : "1"}"
                        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure 2>/dev/null || true
                    `]);
                }
            }

            ToggleRow {
                enabled: Config.tabSwitch.showMinimized
                opacity: enabled ? 1 : 0.5
                text: qsTr("Place minimized windows last")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "minimizedLast" })
                checked: Config.tabSwitch.minimizedLast
                onToggled: GlobalConfig.tabSwitch.minimizedLast = checked
            }

            ToggleRow {
                text: qsTr("Include fullscreen windows")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "showFullscreen" })
                checked: Config.tabSwitch.showFullscreen
                onToggled: GlobalConfig.tabSwitch.showFullscreen = checked
            }

            AppPickerRow {
                label: qsTr("Exclude an application")
                icon: "app_registration"
                exclude: GlobalConfig.tabSwitch.excludedApps
                onSelected: name => GlobalConfig.tabSwitch.excludedApps = [...GlobalConfig.tabSwitch.excludedApps, name]
            }

            Flow {
                Layout.fillWidth: true
                visible: GlobalConfig.tabSwitch.excludedApps.length > 0
                spacing: Tokens.spacing.small

                Repeater {
                    model: GlobalConfig.tabSwitch.excludedApps

                    delegate: RemovableChip {
                        required property string modelData

                        label: modelData
                        onRemoved: GlobalConfig.tabSwitch.excludedApps = GlobalConfig.tabSwitch.excludedApps.filter(name => name !== modelData)
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Appearance")
            enabled: Config.tabSwitch.enabled
            disabledReason: qsTr("Turn on Window switcher above to change these.")

            SelectRow {
                label: qsTr("Layout")
                subtext: qsTr("Use a scrolling carousel, a grid of previews, or compact application icons.")
                active: root.layoutItems.find(item => item.value === Config.tabSwitch.layout) ?? root.layoutItems[0]
                menuItems: root.layoutItems
                onSelected: item => GlobalConfig.tabSwitch.layout = item.value
            }

            StepperRow {
                label: qsTr("Tile size as a percentage")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "previewScale" })
                from: 50
                to: 150
                stepSize: 5
                value: Config.tabSwitch.previewScale
                onMoved: value => GlobalConfig.tabSwitch.previewScale = Math.round(value)
            }

            StepperRow {
                visible: Config.tabSwitch.layout !== TabSwitchLayout.Caelestia
                label: qsTr("Grid columns")
                subtext: qsTr("Use 0 to choose the column count automatically.")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "gridColumns" })
                from: 0
                to: 12
                stepSize: 1
                value: Config.tabSwitch.gridColumns
                onMoved: value => GlobalConfig.tabSwitch.gridColumns = Math.round(value)
            }

            ToggleRow {
                visible: Config.tabSwitch.layout !== TabSwitchLayout.Icons
                text: qsTr("Live window previews")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "livePreviews" })
                checked: Config.tabSwitch.livePreviews
                onToggled: GlobalConfig.tabSwitch.livePreviews = checked
            }

            SelectRow {
                label: qsTr("Window titles")
                active: root.titleItems.find(item => item.value === Config.tabSwitch.titleVisibility) ?? root.titleItems[0]
                menuItems: root.titleItems
                onSelected: item => GlobalConfig.tabSwitch.titleVisibility = item.value
            }

            ToggleRow {
                visible: Config.tabSwitch.layout !== TabSwitchLayout.Icons
                text: qsTr("Include application names in titles")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "showAppName" })
                checked: Config.tabSwitch.showAppName
                onToggled: GlobalConfig.tabSwitch.showAppName = checked
            }

            SelectRow {
                label: qsTr("Window controls")
                subtext: qsTr("You can also use Ctrl+Shift+W to close, Ctrl+Shift+M to minimize or restore, and Ctrl+Shift+F to toggle fullscreen.")
                active: root.controlItems.find(item => item.value === Config.tabSwitch.controlsVisibility) ?? root.controlItems[0]
                menuItems: root.controlItems
                onSelected: item => GlobalConfig.tabSwitch.controlsVisibility = item.value
            }
        }

        SettingsSection {
            title: qsTr("Placement")
            enabled: Config.tabSwitch.enabled
            disabledReason: qsTr("Turn on Window switcher above to change these.")

            SelectRow {
                label: qsTr("Show on")
                active: root.placementItems.find(item => item.value === Config.tabSwitch.placement) ?? root.placementItems[0]
                menuItems: root.placementItems
                onSelected: item => GlobalConfig.tabSwitch.placement = item.value
            }

            TextFieldRow {
                visible: Config.tabSwitch.placement === "named"
                label: qsTr("Screen connector")
                placeholderText: "DP-1"
                subtext: qsTr("Use a connector name such as DP-1. If it is unavailable, the switcher follows the pointer.")
                value: Config.tabSwitch.outputName
                onEditingFinished: value => GlobalConfig.tabSwitch.outputName = value.trim()
            }

            ToggleRow {
                visible: Config.tabSwitch.layout === TabSwitchLayout.Caelestia
                text: qsTr("Center the carousel")
                reset: ({ node: GlobalConfig.tabSwitch, setting: "centered" })
                checked: Config.tabSwitch.centered
                onToggled: GlobalConfig.tabSwitch.centered = checked
            }
        }
    }
}
