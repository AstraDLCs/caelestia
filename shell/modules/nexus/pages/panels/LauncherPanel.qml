pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtCore
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.utils
import qs.modules.launcher.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> browseLayoutItems: [
        MenuItem {
            property int value: LauncherBrowseLayout.Default

            text: qsTr("Default")
        },
        MenuItem {
            property int value: LauncherBrowseLayout.Simple

            text: qsTr("Simple")
        },
        MenuItem {
            property int value: LauncherBrowseLayout.Compact

            text: qsTr("Compact")
        }
    ]

    readonly property list<MenuItem> styleItems: [
        MenuItem {
            property string value: "classic"

            text: qsTr("Classic")
        },
        MenuItem {
            property string value: "modern"

            text: qsTr("Modern")
        }
    ]

    readonly property list<MenuItem> nameOverflowItems: [
        MenuItem {
            property int value: LauncherNameOverflow.Tooltip

            text: qsTr("Tooltip")
        },
        MenuItem {
            property int value: LauncherNameOverflow.Shrink

            text: qsTr("Shrink icon")
        },
        MenuItem {
            property int value: LauncherNameOverflow.Flip

            text: qsTr("Flip icon")
        }
    ]

    title: qsTr("Launcher")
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
                reset: ({ node: GlobalConfig.launcher, setting: "enabled" })
                checked: Config.launcher.enabled
                onToggled: GlobalConfig.launcher.enabled = checked
            }

            ToggleRow {
                text: qsTr("Open at OS logo")
                enabled: Config.launcher.enabled
                subtext: qsTr("Open the launcher anchored to the OS logo button position")
                reset: ({ node: GlobalConfig.launcher, setting: "openAtOsLogo" })
                checked: Config.launcher.openAtOsLogo
                onToggled: GlobalConfig.launcher.openAtOsLogo = checked
            }

            SelectRow {
                enabled: Config.launcher.enabled
                label: qsTr("Launcher style")
                subtext: qsTr("Modern adds an avatar header, sort controls and a power menu at the top")
                active: root.styleItems.find(item => item.value === Style.launcherStyle) ?? root.styleItems[0]
                menuItems: root.styleItems
                onSelected: item => Style.setLauncherStyle(item.value)
            }

            NavRow {
                icon: "account_circle"
                label: qsTr("Custom avatar")
                enabled: Config.launcher.enabled && Style.launcherStyle === "modern"
                opacity: enabled ? 1 : 0.4
                status: Style.avatarPath !== "" ? Style.avatarPath : (enabled ? qsTr("Using your profile picture") : qsTr("Only used by the modern launcher style"))
                onClicked: customAvatarDialog.open()

                FileDialog {
                    id: customAvatarDialog

                    title: qsTr("Custom avatar")
                    filterLabel: qsTr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: path => {
                        Style.setAvatarPath(path);
                    }
                }
            }

            NavRow {
                visible: Style.avatarPath !== ""
                enabled: Config.launcher.enabled
                icon: "restart_alt"
                label: qsTr("Reset custom avatar")
                status: qsTr("Go back to your profile picture")
                onClicked: Style.setAvatarPath("")
            }

            ToggleRow {
                text: qsTr("Alternative logo")
                subtext: qsTr("Use the Caelestia logo or a custom image instead of your distribution's logo")
                checked: GlobalConfig.general.logo !== ""
                reset: ({
                    customGet: () => GlobalConfig.general.logo !== "",
                    customDef: false,
                    customSet: v => GlobalConfig.general.logo = v ? "caelestia" : ""
                })
                onToggled: {
                    if (checked) {
                        if (GlobalConfig.general.logo === "") {
                            GlobalConfig.general.logo = "caelestia";
                        }
                    } else {
                        GlobalConfig.general.logo = "";
                    }
                }
            }

            NavRow {
                visible: GlobalConfig.general.logo !== ""
                icon: "image"
                label: qsTr("Pick custom logo")
                status: GlobalConfig.general.logo.includes("/") ? GlobalConfig.general.logo : qsTr("Select an image from your local files")
                onClicked: customLogoDialog.open()

                FileDialog {
                    id: customLogoDialog

                    title: qsTr("Custom logo")
                    filterLabel: qsTr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: path => {
                        GlobalConfig.general.logo = path;
                    }
                }
            }

            NavRow {
                visible: GlobalConfig.general.logo !== ""
                icon: "palette"
                label: qsTr("KDE icon")
                status: GlobalConfig.general.logo && GlobalConfig.general.logo !== "caelestia" && !GlobalConfig.general.logo.includes("/") ? GlobalConfig.general.logo : qsTr("Pick an icon from your system theme")
                onClicked: kdeIconProcess.running = true

                Process {
                    id: kdeIconProcess

                    command: ["kdialog", "--geticon", "Select Icon"]
                    stdout: StdioCollector {
                        onStreamFinished: {
                            let res = text.trim();
                            if (res) {
                                GlobalConfig.general.logo = res;
                            }
                        }
                    }
                }
            }

            ToggleRow {
                visible: GlobalConfig.general.logo !== "" && GlobalConfig.general.logo !== "caelestia"
                text: qsTr("Tint custom logo")
                subtext: qsTr("Apply the Material You accent color to your custom logo")
                checked: SysInfo.recolourCustomLogo
                // Custom reset: Qt Settings property, not a config node
                reset: ({
                    customGet: () => SysInfo.recolourCustomLogo,
                    customDef: false,
                    customSet: v => SysInfo.recolourCustomLogo = v
                })
                onToggled: SysInfo.recolourCustomLogo = checked
            }

            StepperRow {
                visible: GlobalConfig.general.logo !== "" && GlobalConfig.general.logo !== "caelestia"
                label: qsTr("Logo size")
                value: SysInfo.customLogoSize
                // Custom reset: Qt Settings property, not a config node
                reset: ({
                    customGet: () => SysInfo.customLogoSize,
                    customDef: 100,
                    customSet: v => SysInfo.customLogoSize = v
                })
                from: 50
                to: 200
                stepSize: 10
                onMoved: v => SysInfo.customLogoSize = v
            }

            ToggleRow {
                text: qsTr("Show on hover")
                enabled: Config.launcher.enabled
                subtext: qsTr("Reveal when the cursor reaches the screen edge")
                reset: ({ node: GlobalConfig.launcher, setting: "showOnHover" })
                checked: Config.launcher.showOnHover
                onToggled: GlobalConfig.launcher.showOnHover = checked
            }
        }

        SettingsSection {
            title: qsTr("Display")
            enabled: Config.launcher.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            ToggleRow {
                text: qsTr("Browse apps when search is empty")
                subtext: qsTr("Show the categorized app grid in the launcher when the search field is empty")
                reset: ({ node: GlobalConfig.launcher, setting: "showBrowseOnEmpty" })
                checked: Config.launcher.showBrowseOnEmpty
                onToggled: GlobalConfig.launcher.showBrowseOnEmpty = checked
            }

            ToggleRow {
                text: qsTr("Search the system with KRunner")
                subtext: qsTr("See system-wide results without typing >search.")
                reset: ({ node: GlobalConfig.launcher, setting: "krunnerInSearch" })
                checked: Config.launcher.krunnerInSearch
                onToggled: GlobalConfig.launcher.krunnerInSearch = checked
            }

            SelectRow {
                label: qsTr("App browser layout")
                subtext: qsTr("Default groups apps by category, Simple shows one flat grid, and Compact lists them in rows");
                active: root.browseLayoutItems.find(item => item.value === Config.launcher.browseLayout) ?? root.browseLayoutItems[0]
                menuItems: root.browseLayoutItems
                onSelected: item => GlobalConfig.launcher.browseLayout = item.value
            }

            SelectRow {
                label: qsTr("Truncated app names")
                subtext: qsTr("Tooltip shows the full name on hover, Shrink icon makes room for more lines, and Flip icon turns the tile over")
                active: root.nameOverflowItems.find(item => item.value === Config.launcher.nameOverflow) ?? root.nameOverflowItems[0]
                menuItems: root.nameOverflowItems
                onSelected: item => GlobalConfig.launcher.nameOverflow = item.value
            }

            ToggleRow {
                text: qsTr("Show power menu")
                subtext: qsTr("Shutdown, sleep, logout, and restart from the launcher")
                reset: ({ node: GlobalConfig.launcher, setting: "showPowerMenu" })
                checked: Config.launcher.showPowerMenu
                onToggled: GlobalConfig.launcher.showPowerMenu = checked
            }

            StepperRow {
                label: qsTr("Max items shown")
                reset: ({ node: GlobalConfig.launcher, setting: "maxShown" })
                value: Config.launcher.maxShown
                from: 1
                to: 20
                stepSize: 1
                onMoved: v => GlobalConfig.launcher.maxShown = v
            }

            StepperRow {
                label: qsTr("Max wallpapers")
                reset: ({ node: GlobalConfig.launcher, setting: "maxWallpapers" })
                value: Config.launcher.maxWallpapers
                from: 1
                to: 30
                stepSize: 1
                onMoved: v => GlobalConfig.launcher.maxWallpapers = v
            }

            StepperRow {
                label: qsTr("Hover trigger depth")
                subtext: qsTr("Distance in from the screen edge that opens the launcher")
                enabled: Config.launcher.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.launcher, setting: "hoverThickness" })
                value: Config.launcher.hoverThickness
                from: 1
                to: 100
                stepSize: 1
                onMoved: v => GlobalConfig.launcher.hoverThickness = v
            }

            StepperRow {
                label: qsTr("Hover trigger width")
                subtext: qsTr("How much of the bottom edge opens the launcher, as a percentage of its width")
                enabled: Config.launcher.showOnHover
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.launcher, setting: "hoverWidth" })
                value: Config.launcher.hoverWidth
                from: 10
                to: 100
                stepSize: 5
                onMoved: v => GlobalConfig.launcher.hoverWidth = v
            }

            StepperRow {
                label: qsTr("Drag threshold")
                subtext: qsTr("Pixels dragged before the launcher opens")
                reset: ({ node: GlobalConfig.launcher, setting: "dragThreshold" })
                value: Config.launcher.dragThreshold
                from: 0
                to: 200
                stepSize: 5
                onMoved: v => GlobalConfig.launcher.dragThreshold = v
            }
        }

        SettingsSection {
            title: qsTr("Behavior")
            enabled: Config.launcher.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            ToggleRow {
                text: qsTr("Vim keybinds")
                subtext: qsTr("Navigate results with Ctrl+hjkl")
                reset: ({ node: GlobalConfig.launcher, setting: "vimKeybinds" })
                checked: GlobalConfig.launcher.vimKeybinds
                onToggled: GlobalConfig.launcher.vimKeybinds = checked
            }

            ToggleRow {
                text: qsTr("Enable dangerous actions")
                subtext: qsTr("Allow actions that shut down or log out")
                reset: ({ node: GlobalConfig.launcher, setting: "enableDangerousActions" })
                checked: GlobalConfig.launcher.enableDangerousActions
                onToggled: GlobalConfig.launcher.enableDangerousActions = checked
            }
        }

        SettingsSection {
            title: qsTr("Fuzzy search")
            enabled: Config.launcher.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")

            ToggleRow {
                text: qsTr("Apps")
                reset: ({ node: GlobalConfig.launcher.useFuzzy, setting: "apps" })
                checked: GlobalConfig.launcher.useFuzzy.apps
                onToggled: GlobalConfig.launcher.useFuzzy.apps = checked
            }

            ToggleRow {
                text: qsTr("Actions")
                reset: ({ node: GlobalConfig.launcher.useFuzzy, setting: "actions" })
                checked: GlobalConfig.launcher.useFuzzy.actions
                onToggled: GlobalConfig.launcher.useFuzzy.actions = checked
            }

            ToggleRow {
                text: qsTr("Schemes")
                reset: ({ node: GlobalConfig.launcher.useFuzzy, setting: "schemes" })
                checked: GlobalConfig.launcher.useFuzzy.schemes
                onToggled: GlobalConfig.launcher.useFuzzy.schemes = checked
            }

            ToggleRow {
                text: qsTr("Variants")
                reset: ({ node: GlobalConfig.launcher.useFuzzy, setting: "variants" })
                checked: GlobalConfig.launcher.useFuzzy.variants
                onToggled: GlobalConfig.launcher.useFuzzy.variants = checked
            }

            ToggleRow {
                text: qsTr("Wallpapers")
                reset: ({ node: GlobalConfig.launcher.useFuzzy, setting: "wallpapers" })
                checked: GlobalConfig.launcher.useFuzzy.wallpapers
                onToggled: GlobalConfig.launcher.useFuzzy.wallpapers = checked
            }
        }
    }
}
