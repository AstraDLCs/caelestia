pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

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

        SectionHeader {
            first: true
            text: qsTr("Cursor theme")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            Variants {
                id: lightVariants

                model: root.themes

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    value: modelData.value
                    icon: "mouse"
                    preview: modelData.preview ?? ""
                }
            }

            SelectRow {
                first: true
                label: qsTr("Light mode")
                subtext: qsTr("Used while the shell is in light mode")
                menuItems: lightVariants.instances
                active: menuItems.find(item => item.value === GlobalConfig.appearance.cursorThemeLight) ?? null
                fallbackText: root.labelFor(GlobalConfig.appearance.cursorThemeLight)
                fallbackIcon: "mouse"
                onSelected: item => GlobalConfig.appearance.cursorThemeLight = item.value
            }

            Variants {
                id: darkVariants

                model: root.themes

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    value: modelData.value
                    icon: "mouse"
                    preview: modelData.preview ?? ""
                }
            }

            SelectRow {
                last: true
                label: qsTr("Dark mode")
                subtext: qsTr("Used while the shell is in dark mode")
                menuItems: darkVariants.instances
                active: menuItems.find(item => item.value === GlobalConfig.appearance.cursorThemeDark) ?? null
                fallbackText: root.labelFor(GlobalConfig.appearance.cursorThemeDark)
                fallbackIcon: "mouse"
                onSelected: item => GlobalConfig.appearance.cursorThemeDark = item.value
            }
        }

        SectionHeader {
            text: qsTr("Cursor size")
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            StepperRow {
                first: true
                last: true
                label: qsTr("Size")
                subtext: qsTr("In pixels; a theme uses its nearest available size")
                reset: ({ node: GlobalConfig.appearance, setting: "cursorSize" })
                value: GlobalConfig.appearance.cursorSize
                from: 16
                to: 128
                stepSize: 4
                onMoved: v => GlobalConfig.appearance.cursorSize = v
            }
        }
    }
}
