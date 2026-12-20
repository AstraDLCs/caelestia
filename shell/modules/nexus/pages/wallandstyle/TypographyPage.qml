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

    readonly property var fontPresets: [
        { label: qsTr("Follow system"), value: "" },
        { label: "Google Sans Flex", value: "GoogleSansFlex" },
        { label: "Rubik", value: "Rubik" }
    ]

    readonly property var monoPresets: [
        { label: qsTr("Follow system"), value: "" },
        { label: "CaskaydiaCove NF", value: "CaskaydiaCove NF" },
        { label: "JetBrainsMono Nerd Font", value: "JetBrainsMono Nerd Font" }
    ]

    readonly property var fontMenuModel: root.menuModel(root.fontPresets, GlobalConfig.appearance.font.body.family)
    readonly property var monoMenuModel: root.menuModel(root.monoPresets, GlobalConfig.appearance.font.mono.family)
    readonly property string fontLabel: root.labelFor(root.fontMenuModel, GlobalConfig.appearance.font.body.family)
    readonly property string monoLabel: root.labelFor(root.monoMenuModel, GlobalConfig.appearance.font.mono.family)
    readonly property bool dirty: [GlobalConfig.appearance.font, GlobalConfig.appearance.spacing, GlobalConfig.appearance.padding].some(n => n.overrides.length > 0)

    function menuModel(presets: var, current: string): var {
        const items = [];
        if (current && !presets.some(p => p.value === current))
            items.push({ label: current, value: current });
        items.push(...presets);
        items.push({ label: qsTr("Choose system font"), value: "__pick__" });
        return items;
    }

    function labelFor(items: var, current: string): string {
        const item = items.find(i => i.value === current);
        return item ? item.label : (current || qsTr("Follow system"));
    }

    function applyFont(family: string): void {
        GlobalConfig.appearance.font.headline.family = family;
        GlobalConfig.appearance.font.title.family = family;
        GlobalConfig.appearance.font.body.family = family;
        GlobalConfig.appearance.font.label.family = family;
    }

    function applyMonoFont(family: string): void {
        GlobalConfig.appearance.font.mono.family = family;
    }

    isSubPage: true
    title: qsTr("Typography")

    headerActions: [
        IconTextButton {
            text: qsTr("Reset typography")
            icon: "restart_alt"
            type: TextButton.Tonal
            enabled: root.dirty
            onClicked: {
                const font = GlobalConfig.appearance.font;
                const spacing = GlobalConfig.appearance.spacing;
                const padding = GlobalConfig.appearance.padding;
                font.resetOption("followSystemScale");
                font.resetOption("scale");
                spacing.resetOption("scale");
                padding.resetOption("scale");
            }
        }
    ]

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Font")

            Variants {
                id: fontVariants

                model: root.fontMenuModel

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    value: modelData.value
                    icon: modelData.value === "__pick__" ? "search" : "font_download"
                }
            }

            SelectRow {
                label: qsTr("Font")
                subtext: qsTr("Used by every text style in the shell")
                menuItems: fontVariants.instances
                active: menuItems.find(i => i.value === GlobalConfig.appearance.font.body.family) ?? null
                fallbackText: root.fontLabel
                onSelected: item => {
                    if (item.value === "__pick__")
                        fontPicker.open = true;
                    else
                        root.applyFont(item.value);
                }
            }

            FontPickerRow {
                id: fontPicker

                visible: false
                label: qsTr("System font")
                rootParent: root.flickable
                onFontSelected: family => root.applyFont(family)
            }
        }

        SettingsSection {
            title: qsTr("Monospace")

            Variants {
                id: monoVariants

                model: root.monoMenuModel

                MenuItem {
                    required property var modelData

                    text: modelData.label
                    value: modelData.value
                    icon: modelData.value === "__pick__" ? "search" : "font_download"
                }
            }

            SelectRow {
                label: qsTr("Monospace font")
                subtext: qsTr("Used by code, terminal previews and fixed width labels")
                menuItems: monoVariants.instances
                active: menuItems.find(i => i.value === GlobalConfig.appearance.font.mono.family) ?? null
                fallbackText: root.monoLabel
                onSelected: item => {
                    if (item.value === "__pick__")
                        monoPicker.open = true;
                    else
                        root.applyMonoFont(item.value);
                }
            }

            FontPickerRow {
                id: monoPicker

                visible: false
                mono: true
                label: qsTr("Monospace font")
                rootParent: root.flickable
                onFontSelected: family => root.applyMonoFont(family)
            }
        }

        SettingsSection {
            title: qsTr("Scale")
            description: qsTr("Multipliers applied on top of the built-in type sizes.")

            ToggleRow {
                text: qsTr("Follow system text size")
                subtext: qsTr("Match the text size set in KDE's settings")
                reset: ({ node: GlobalConfig.appearance.font, setting: "followSystemScale" })
                checked: GlobalConfig.appearance.font.followSystemScale
                onToggled: {
                    GlobalConfig.appearance.font.followSystemScale = checked;
                    GlobalConfig.save();
                }
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.font, setting: "scale" })
                label: qsTr("Font scale")
                subtext: qsTr("Multiplies every text size in the shell")
                value: GlobalConfig.appearance.font.scale
                from: 0.5
                to: 2
                stepSize: 0.05
                enabled: !GlobalConfig.appearance.font.followSystemScale
                onMoved: v => {
                    GlobalConfig.appearance.font.scale = v;
                    GlobalConfig.appearance.font.followSystemScale = false;
                    GlobalConfig.save();
                }
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.spacing, setting: "scale" })
                label: qsTr("Spacing scale")
                value: GlobalConfig.appearance.spacing.scale
                from: 0.5
                to: 2
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.spacing.scale = v
            }

            StepperRow {
                reset: ({ node: GlobalConfig.appearance.padding, setting: "scale" })
                label: qsTr("Padding scale")
                value: GlobalConfig.appearance.padding.scale
                from: 0.5
                to: 2
                stepSize: 0.05
                onMoved: v => GlobalConfig.appearance.padding.scale = v
            }
        }
    }
}
