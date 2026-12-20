pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> alignmentItems: [
        MenuItem {
            property int value: 0

            text: qsTr("Left")
        },
        MenuItem {
            property int value: 1

            text: qsTr("Center")
        },
        MenuItem {
            property int value: 2

            text: qsTr("Right")
        }
    ]

    readonly property list<MenuItem> musicStyles: [
        MenuItem {
            property string value: "classic"

            text: qsTr("Classic orb and bottom bars")
        },
        MenuItem {
            property string value: "circular"

            text: qsTr("Orb with circular bars")
        },
        MenuItem {
            property string value: "record"

            text: qsTr("Vinyl record with circular bars")
        }
    ]

    readonly property list<MenuItem> visualizerProfiles: [
        MenuItem {
            property string value: "double_reversed"

            text: qsTr("Double reversed")
        },
        MenuItem {
            property string value: "user"

            text: qsTr("User defined")
        },
        MenuItem {
            property string value: "single"

            text: qsTr("Single")
        },
        MenuItem {
            property string value: "circle"

            text: qsTr("Circle")
        }
    ]

    readonly property list<MenuItem> visualizerEngines: [
        MenuItem {
            property string value: "auto"

            text: qsTr("Auto")
        },
        MenuItem {
            property string value: "quickshell"

            text: qsTr("Quickshell")
        },
        MenuItem {
            property string value: "plasma"

            text: qsTr("Plasma")
        }
    ]

    readonly property bool usesBuiltInVisualizer: Config.background.visualiser.engine === "quickshell" || (Config.background.visualiser.engine !== "plasma" && !Config.background.disableQuickshellDesktop && (Config.background.wallpaperEnabled || !PlasmaWidgets.hasVisualizer))
    readonly property bool visualizerAvailable: usesBuiltInVisualizer ? Audio.cava !== null : (PlasmaWidgets.hasVisualizer && (Config.background.visualiser.engine === "plasma" || !Config.background.wallpaperEnabled))
    readonly property bool hasMediaShapes: Object.values(DesktopLayout.widgets).some(widget => widget.type === "shapes")

    isSubPage: true
    title: qsTr("Desktop Addons")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Desktop clock")
            Layout.fillWidth: true
            enabled: !Config.background.disableQuickshellDesktop
            disabledReason: qsTr("Turn off Disable Quickshell desktop to use desktop addons.")
            spacing: 0

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Invert colors")
                reset: ({ node: GlobalConfig.background.desktopClock, setting: "invertColors" })
                checked: Config.background.desktopClock.invertColors
                onToggled: GlobalConfig.background.desktopClock.invertColors = checked
            }
        }

        SettingsSection {
            title: qsTr("Desktop lyrics")
            enabled: !Config.background.disableQuickshellDesktop
            disabledReason: qsTr("Turn off Disable Quickshell desktop to use desktop addons.")

            SelectRow {
                Layout.fillWidth: true
                label: qsTr("Alignment")
                active: {
                    for (let i = 0; i < root.alignmentItems.length; i++) {
                        if (root.alignmentItems[i].value === Config.background.desktopLyrics.alignment)
                            return root.alignmentItems[i];
                    }
                    return root.alignmentItems[1];
                }
                menuItems: root.alignmentItems
                onSelected: item => GlobalConfig.background.desktopLyrics.alignment = item.value
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Invert colors")
                reset: ({ node: GlobalConfig.background.desktopLyrics, setting: "invertColors" })
                checked: Config.background.desktopLyrics.invertColors
                onToggled: GlobalConfig.background.desktopLyrics.invertColors = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Auto-hide lyrics")
                subtext: qsTr("Hide lyrics when a window is open")
                reset: ({ node: GlobalConfig.background.desktopLyrics, setting: "autoHide" })
                checked: Config.background.desktopLyrics.autoHide
                onToggled: GlobalConfig.background.desktopLyrics.autoHide = checked
            }
        }

        SettingsSection {
            title: qsTr("Visualizer")

            action: SectionAction {
                text: qsTr("Troubleshooting")
                onClicked: Qt.openUrlExternally("https://github.com/caelestia-kde/caelestia/blob/main/docs/TROUBLESHOOTING.md#79-desktop-audio-visualizer")
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable
                opacity: enabled ? 1 : 0.5
                text: qsTr("Enable Visualizer")
                subtext: root.usesBuiltInVisualizer
                    ? qsTr("Show audio bars over the built-in wallpaper")
                    : qsTr("Show audio visualizer on desktop")
                reset: ({ node: GlobalConfig.background.visualiser, setting: "enabled" })
                checked: Config.background.visualiser.enabled
                onToggled: {
                    PlasmaWidgets.setWidgetEnabled("visualizer", checked);
                }
            }

            SelectRow {
                Layout.fillWidth: true
                visible: root.usesBuiltInVisualizer && !Config.background.disableQuickshellDesktop
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled && root.hasMediaShapes
                opacity: enabled ? 1 : 0.5
                label: qsTr("Music visualizer style")
                subtext: root.hasMediaShapes
                    ? qsTr("Choose a style for the desktop visualizer")
                    : qsTr("Add a Media Shapes widget to use circular styles")
                menuItems: root.musicStyles
                active: !Config.background.visualiser.immersiveMusic ? root.musicStyles[0]
                    : Config.background.visualiser.vinylRecord ? root.musicStyles[2] : root.musicStyles[1]
                onSelected: item => {
                    GlobalConfig.background.visualiser.vinylRecord = item.value === "record";
                    GlobalConfig.background.visualiser.immersiveMusic = item.value !== "classic";
                }
            }

            SliderRow {
                Layout.fillWidth: true
                visible: root.usesBuiltInVisualizer && !Config.background.disableQuickshellDesktop
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                label: qsTr("Center gap")
                subtext: qsTr("Space left between the two halves of the visualizer")
                valueLabel: qsTr("%1%").arg(Math.round(value * 100))
                reset: ({ node: GlobalConfig.background.visualiser, setting: "centerGap" })
                value: Config.background.visualiser.centerGap
                onMoved: v => GlobalConfig.background.visualiser.centerGap = v
            }

            SelectRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                label: qsTr("Engine")
                subtext: qsTr("Choose which visualizer renderer to use")
                menuItems: root.visualizerEngines
                active: {
                    for (let i = 0; i < root.visualizerEngines.length; i++) {
                        if (root.visualizerEngines[i].value === (Config.background.visualiser.engine || "auto"))
                            return root.visualizerEngines[i];
                    }
                    return root.visualizerEngines[0];
                }
                onSelected: item => GlobalConfig.background.visualiser.engine = item.value
            }

            SelectRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                visible: !root.usesBuiltInVisualizer
                label: qsTr("Profile")
                subtext: qsTr("Visualizer layout and style preset")
                menuItems: root.visualizerProfiles
                active: {
                    for (let i = 0; i < root.visualizerProfiles.length; i++) {
                        if (root.visualizerProfiles[i].value === (Config.background.visualiser.profile || "double_reversed"))
                            return root.visualizerProfiles[i];
                    }
                    return root.visualizerProfiles[0];
                }
                onSelected: item => {
                    PlasmaWidgets.setVisualizerProfile(item.value);
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                text: qsTr("Auto-hide visualizer")
                subtext: qsTr("Hide visualizer when a window is maximized on active workspace")
                reset: ({ node: GlobalConfig.background.visualiser, setting: "autoHide" })
                checked: Config.background.visualiser.autoHide
                onToggled: GlobalConfig.background.visualiser.autoHide = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled && Config.background.visualiser.autoHide
                opacity: enabled ? 1 : 0.5
                text: qsTr("Hide on all monitors")
                subtext: qsTr("Also hide on all other monitors if disabled by a window")
                reset: ({ node: GlobalConfig.background.visualiser, setting: "hideOnAllMonitors" })
                checked: Config.background.visualiser.hideOnAllMonitors
                onToggled: GlobalConfig.background.visualiser.hideOnAllMonitors = checked
            }

            SettingsRow {
                Layout.fillWidth: true
                enabled: root.visualizerAvailable && Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                icon: "info"
                wrapSubtext: true
                visible: !root.usesBuiltInVisualizer
                label: qsTr("Configure Visualizer")
                subtext: qsTr("Right-click the desktop, choose Edit Plasma Widgets, then right-click the visualizer and choose Configure")
            }
        }

        SettingsSection {
            title: qsTr("Music snowfall")
            Layout.fillWidth: true
            spacing: 0

            ToggleRow {
                Layout.fillWidth: true
                enabled: !Config.background.disableQuickshellDesktop
                opacity: enabled ? 1 : 0.5
                text: qsTr("Enable music snowfall")
                subtext: qsTr("Show falling particles on the desktop while music is playing")
                reset: ({ node: GlobalConfig.background.musicSnowfall, setting: "enabled" })
                checked: Config.background.musicSnowfall.enabled
                onToggled: GlobalConfig.background.musicSnowfall.enabled = checked
            }
        }

        SettingsSection {
            title: qsTr("Media shapes")
            Layout.fillWidth: true
            enabled: !Config.background.disableQuickshellDesktop
            disabledReason: qsTr("Turn off Disable Quickshell desktop to use desktop addons.")
            spacing: 0

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Auto-hide media shapes")
                subtext: qsTr("Hide media shapes when a window is open")
                reset: ({ node: GlobalConfig.background.desktopShapes, setting: "autoHide" })
                checked: Config.background.desktopShapes.autoHide
                onToggled: GlobalConfig.background.desktopShapes.autoHide = checked
            }
        }
    }
}
