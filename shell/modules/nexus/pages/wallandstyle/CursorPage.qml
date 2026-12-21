pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var appearance: GlobalConfig.appearance
    readonly property var themes: Cursors.themes

    function labelFor(theme: string): string {
        const item = (root.themes ?? []).find(entry => entry.value === theme);
        return item ? item.label : theme;
    }

    isSubPage: true
    title: qsTr("Cursor")

    Component.onCompleted: Cursors.refresh()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledText {
            Layout.fillWidth: true
            text: qsTr("The pointer follows the shell's light and dark mode. Pick a theme for each mode; the size applies to both.")
            color: Colours.palette.m3onSurfaceVariant
            font: NexusStyle.secondaryFont
            wrapMode: Text.WordWrap
        }

        SettingsSection {
            title: qsTr("Cursor theme")

            CursorThemeRow {
                label: qsTr("Light mode")
                subtext: qsTr("Used while the shell is in light mode")
                settingKey: "cursorThemeLight"
                currentTheme: GlobalConfig.appearance.cursorThemeLight
                onSelected: item => GlobalConfig.appearance.cursorThemeLight = item.value
            }

            CursorThemeRow {
                label: qsTr("Dark mode")
                subtext: qsTr("Used while the shell is in dark mode")
                settingKey: "cursorThemeDark"
                currentTheme: GlobalConfig.appearance.cursorThemeDark
                onSelected: item => GlobalConfig.appearance.cursorThemeDark = item.value
            }
        }

        SettingsSection {
            title: qsTr("Cursor size")

            StepperRow {
                label: qsTr("Size")
                subtext: qsTr("In pixels; a theme uses its nearest available size")
                reset: ({
                    customGet: () => GlobalConfig.appearance.cursorSize,
                    customDef: root.appearance.descriptorFor("cursorSize").defaultValue,
                    customSet: v => GlobalConfig.appearance.cursorSize = v
                })
                value: GlobalConfig.appearance.cursorSize
                from: 16
                to: 128
                stepSize: 4
                onMoved: v => GlobalConfig.appearance.cursorSize = v
            }
        }
    }

    component CursorThemeRow: SelectRow {
        id: row

        required property string settingKey
        required property string currentTheme

        menuItems: themeVariants.instances
        fallbackText: root.labelFor(row.currentTheme)
        fallbackIcon: "mouse"

        Binding {
            target: row
            property: "active"
            value: row.menuItems.find(item => item.value === row.currentTheme)
                ?? row.menuItems.find(item => item.value === CursorThemeBridge.initialTheme)
                ?? null
        }

        Variants {
            id: themeVariants

            model: root.themes

            MenuItem {
                required property var modelData

                text: modelData.label
                value: modelData.value
                icon: "mouse"
                preview: modelData.preview ?? ""
            }
        }
    }
}
