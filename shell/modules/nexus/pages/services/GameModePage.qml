import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.images
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Game Mode")
    isSubPage: true

    ColumnLayout {
        id: layout

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Auto-enable rules")

            ToggleRow {
                text: qsTr("Enable automatically")
                subtext: qsTr("Turn on game mode when a target window is focused or running")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "autoEnable" })
                checked: GlobalConfig.utilities.gameMode.autoEnable
                onToggled: GlobalConfig.utilities.gameMode.autoEnable = checked
            }

            NavRow {
                icon: "ads_click"
                enabled: GlobalConfig.utilities.gameMode.autoEnable
                label: qsTr("Target windows")
                status: qsTr("Add or remove auto-enable targets")
                onClicked: root.nState.openSubPage("gameModeTargets")
            }
        }

        SettingsSection {
            title: qsTr("Hyprland overrides")
            visible: GameMode.onHyprland

            ToggleRow {
                text: qsTr("Disable animations")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableHyprlandAnimations" })
                checked: GlobalConfig.utilities.gameMode.disableHyprlandAnimations
                onToggled: GlobalConfig.utilities.gameMode.disableHyprlandAnimations = checked
            }
            ToggleRow {
                text: qsTr("Disable blur")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableHyprlandBlur" })
                checked: GlobalConfig.utilities.gameMode.disableHyprlandBlur
                onToggled: GlobalConfig.utilities.gameMode.disableHyprlandBlur = checked
            }
            ToggleRow {
                text: qsTr("Disable gaps and rounding")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableHyprlandGaps" })
                checked: GlobalConfig.utilities.gameMode.disableHyprlandGaps
                onToggled: GlobalConfig.utilities.gameMode.disableHyprlandGaps = checked
            }
            ToggleRow {
                text: qsTr("Disable shadows")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableHyprlandShadows" })
                checked: GlobalConfig.utilities.gameMode.disableHyprlandShadows
                onToggled: GlobalConfig.utilities.gameMode.disableHyprlandShadows = checked
            }
            ToggleRow {
                text: qsTr("Disable window transparency")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableWindowTransparency" })
                checked: GlobalConfig.utilities.gameMode.disableWindowTransparency
                onToggled: GlobalConfig.utilities.gameMode.disableWindowTransparency = checked
            }
        }

        SettingsSection {
            title: qsTr("KDE desktop effects")
            description: qsTr("Game mode switches these off for as long as it is on.")
            visible: !GameMode.onHyprland

            SettingsRow {
                icon: "animation"
                label: qsTr("Animations")
                subtext: qsTr("Disabled while game mode is on")
                wrapSubtext: true
            }

            SettingsRow {
                icon: "blur_on"
                label: qsTr("Blur")
                subtext: qsTr("Disabled while game mode is on")
                wrapSubtext: true
            }

            SettingsRow {
                icon: "video_settings"
                label: qsTr("Video wallpaper")
                subtext: qsTr("Paused while game mode is on")
                wrapSubtext: true
            }
        }

        SettingsSection {
            title: qsTr("Caelestia feature overrides")

            ToggleRow {
                text: qsTr("Disable shell transparency")
                enabled: Config.appearance.transparency.enabled
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableShellTransparency" })
                checked: GlobalConfig.utilities.gameMode.disableShellTransparency
                onToggled: GlobalConfig.utilities.gameMode.disableShellTransparency = checked
            }
            ToggleRow {
                text: qsTr("Disable toast notifications transparency")
                enabled: Config.utilities.toasts.transparency
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableToastTransparency" })
                checked: GlobalConfig.utilities.gameMode.disableToastTransparency
                onToggled: GlobalConfig.utilities.gameMode.disableToastTransparency = checked
            }
            ToggleRow {
                text: qsTr("Disable desktop lyrics")
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableDesktopLyrics" })
                checked: GlobalConfig.utilities.gameMode.disableDesktopLyrics
                onToggled: GlobalConfig.utilities.gameMode.disableDesktopLyrics = checked
            }
            ToggleRow {
                text: qsTr("Disable visualizer")
                enabled: Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.utilities.gameMode, setting: "disableVisualizer" })
                checked: GlobalConfig.utilities.gameMode.disableVisualizer
                onToggled: GlobalConfig.utilities.gameMode.disableVisualizer = checked
            }
        }
    }
}
