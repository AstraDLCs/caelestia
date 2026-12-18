pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    property string pendingPreset: ""

    function requestPreset(id: string): void {
        if (PerformancePresets.blocked)
            return;
        root.pendingPreset = id;
        confirmDialog.open();
    }

    isSubPage: true
    title: qsTr("Performance")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Pick how much of the shell's visual work stays on. The first preset you apply saves the values you have now, and Restore my settings brings them back.")
            color: Colours.palette.m3onSurfaceVariant
            font: NexusStyle.secondaryFont
            wrapMode: Text.WordWrap
        }

        StyledText {
            visible: PerformancePresets.blocked
            Layout.fillWidth: true
            text: qsTr("Game Mode is on and already controls the compositor's blur and animations. Turn it off before applying a preset.")
            color: Colours.palette.m3error
            font: NexusStyle.secondaryFont
            wrapMode: Text.WordWrap
        }

        SettingsSection {
            title: qsTr("Presets")
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: PerformancePresets.presets

                delegate: RowButton {
                    required property int index
                    required property var modelData

                    readonly property bool active: PerformancePresets.isActive(modelData.id)

                    first: index === 0
                    last: index === PerformancePresets.presets.length - 1
                    isSelected: active
                    icon: modelData.icon
                    text: modelData.name
                    subtext: modelData.description
                    trailingIcon: active ? "check_circle" : ""
                    onClicked: root.requestPreset(modelData.id)
                }
            }
        }

        SettingsSection {
            title: qsTr("Desktop widgets")
            Layout.fillWidth: true
            enabled: !Config.background.disableQuickshellDesktop
            disabledReason: qsTr("Turn off Disable Quickshell desktop to use desktop widgets.")
            spacing: 0

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Only run widgets when the desktop is visible")
                subtext: qsTr("Pause desktop widgets and background effects while a maximized or fullscreen window covers the desktop")
                reset: ({ node: GlobalConfig.background, setting: "onlyRunWidgetsWhenVisible" })
                checked: Config.background.onlyRunWidgetsWhenVisible
                onToggled: GlobalConfig.background.onlyRunWidgetsWhenVisible = checked
            }
        }

        SettingsSection {
            title: qsTr("Your settings")
            visible: PerformancePresets.hasSnapshot

            RowButton {
                visible: PerformancePresets.hasSnapshot
                icon: "settings_backup_restore"
                text: qsTr("Restore my settings")
                subtext: qsTr("Put back the values from before the preset")
                trailingIcon: "undo"
                onClicked: restoreDialog.open()
            }

            StyledText {
                visible: !PerformancePresets.hasSnapshot
                Layout.fillWidth: true
                text: qsTr("The values to restore are saved the first time you apply a preset.")
                color: Colours.palette.m3onSurfaceVariant
                font: NexusStyle.secondaryFont
                wrapMode: Text.WordWrap
            }

            NexusDialog {
                id: confirmDialog

                readonly property var preset: PerformancePresets.presetById(root.pendingPreset)

                title: preset ? qsTr("Apply %1?").arg(preset.name) : ""
                message: preset ? qsTr("%1 Your current values are saved first, and Restore my settings brings them back.").arg(preset.warning) : ""
                confirmText: qsTr("Apply")
                onConfirmed: PerformancePresets.applyPreset(root.pendingPreset)
            }

            NexusDialog {
                id: restoreDialog

                title: qsTr("Restore my settings?")
                message: qsTr("This puts back every effect value from before you applied a preset, including the compositor's blur and animations.")
                confirmText: qsTr("Restore")
                cancelText: qsTr("Cancel")
                onConfirmed: PerformancePresets.restore()
            }
        }
    }
}
