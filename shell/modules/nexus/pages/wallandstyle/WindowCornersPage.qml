pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var corners: GlobalConfig.appearance.windowCorners
    readonly property bool controlsEnabled: WindowRounding.available && GlobalConfig.appearance.windowRounding

    isSubPage: true
    title: qsTr("Window Corners")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledText {
            text: qsTr("Managed by Caelestia using KWin's Rounded Corners effect. Changes apply immediately and stay synced across theme and shell reloads.")
            color: Colours.palette.m3onSurfaceVariant
            font: NexusStyle.secondaryFont
            wrapMode: Text.WordWrap
            Layout.fillWidth: true
        }

        SettingsSection {
            title: qsTr("General")

            ToggleRow {
                reset: ({ node: GlobalConfig.appearance, setting: "windowRounding" })
                text: qsTr("Rounded window corners")
                subtext: !WindowRounding.available ? qsTr("The rounded corners effect is not installed") : WindowRounding.failed ? qsTr("The rounded corners effect could not be loaded") : qsTr("Round the corners of application windows")
                checked: WindowRounding.available && GlobalConfig.appearance.windowRounding
                enabled: WindowRounding.available
                onToggled: GlobalConfig.appearance.windowRounding = checked
            }

            CornerToggle {
                settingKey: "nativeShadows"
                text: qsTr("Native window shadows")
                subtext: qsTr("Keep the window decoration's own drop shadows")
            }
        }

        SettingsSection {
            title: qsTr("Window states")

            CornerToggle {
                settingKey: "roundMaximize"
                text: qsTr("Round maximized windows")
                subtext: qsTr("Apply corner rounding when a window is maximized")
            }

            CornerToggle {
                settingKey: "outlineMaximize"
                text: qsTr("Outline maximized windows")
                subtext: qsTr("Draw the border outline around maximized windows")
            }

            CornerToggle {
                settingKey: "roundTile"
                text: qsTr("Round tiled windows")
                subtext: qsTr("Apply corner rounding to tiled windows")
            }

            CornerToggle {
                settingKey: "outlineTile"
                text: qsTr("Outline tiled windows")
                subtext: qsTr("Draw the border outline around tiled windows")
            }

            CornerToggle {
                settingKey: "roundFullScreen"
                text: qsTr("Round fullscreen windows")
                subtext: qsTr("Apply corner rounding in fullscreen mode")
            }

            CornerToggle {
                settingKey: "outlineFullScreen"
                text: qsTr("Outline fullscreen windows")
                subtext: qsTr("Draw the border outline in fullscreen mode")
            }
        }

        SettingsSection {
            title: qsTr("Outline")

            OutlineStepper {
                settingKey: "outlineThickness"
                label: qsTr("Active outline thickness")
                subtext: qsTr("Pixels (0 hides the outline on the focused window)")
                from: 0
                to: 5
                stepSize: 0.25
            }

            OutlineStepper {
                settingKey: "inactiveOutlineThickness"
                label: qsTr("Inactive outline thickness")
                subtext: qsTr("Pixels (0 hides the outline on unfocused windows)")
                from: 0
                to: 5
                stepSize: 0.25
            }

            OutlineStepper {
                settingKey: "activeOutlineAlpha"
                label: qsTr("Active outline opacity")
                subtext: qsTr("0 to 255")
                from: 0
                to: 255
                stepSize: 5
            }

            OutlineStepper {
                settingKey: "inactiveOutlineAlpha"
                label: qsTr("Inactive outline opacity")
                subtext: qsTr("0 to 255")
                from: 0
                to: 255
                stepSize: 5
            }
        }

        SettingsSection {
            title: qsTr("Advanced")

            NavRow {
                readonly property bool configAvailable: WindowRounding.available && Launch.effectKcmAvailable("kwin_shapecorners_config")

                icon: "open_in_new"
                label: qsTr("ShapeCorners effect dialog")
                status: !WindowRounding.available ? qsTr("The rounded corners effect is not installed") : configAvailable ? qsTr("For options not managed here, such as window exclusions") : qsTr("The Rounded Corners settings module is not installed")
                enabled: configAvailable
                onClicked: Launch.effectKcm("kwin_shapecorners_config")
            }
        }
    }

    component CornerToggle: ToggleRow {
        required property string settingKey

        reset: ({ node: root.corners, setting: settingKey })
        checked: Boolean(root.corners[settingKey])
        enabled: root.controlsEnabled
        onToggled: root.corners[settingKey] = checked
    }

    component OutlineStepper: StepperRow {
        required property string settingKey

        reset: ({ node: root.corners, setting: settingKey })
        value: Number(root.corners[settingKey])
        enabled: root.controlsEnabled
        onMoved: v => root.corners[settingKey] = v
    }
}
