pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> scaleItems: [
        MenuItem {
            text: "100%"
            value: "1"
        },
        MenuItem {
            text: "125%"
            value: "1.25"
        },
        MenuItem {
            text: "150%"
            value: "1.5"
        },
        MenuItem {
            text: "160%"
            value: "1.6"
        },
        MenuItem {
            text: "170%"
            value: "1.7"
        },
        MenuItem {
            text: "175%"
            value: "1.75"
        },
        MenuItem {
            text: "200%"
            value: "2"
        },
        MenuItem {
            text: "250%"
            value: "2.5"
        },
        MenuItem {
            text: "300%"
            value: "3"
        }
    ]

    readonly property list<MenuItem> rotationItems: [
        MenuItem {
            text: qsTr("Normal")
            value: 1
        },
        MenuItem {
            text: qsTr("Left")
            value: 2
        },
        MenuItem {
            text: qsTr("Upside down")
            value: 4
        },
        MenuItem {
            text: qsTr("Right")
            value: 8
        }
    ]

    readonly property list<MenuItem> vrrItems: [
        MenuItem {
            text: qsTr("Never")
            value: 0
        },
        MenuItem {
            text: qsTr("Always")
            value: 1
        },
        MenuItem {
            text: qsTr("Automatic")
            value: 2
        }
    ]

    readonly property list<MenuItem> rgbRangeItems: [
        MenuItem {
            text: qsTr("Automatic")
            value: 0
        },
        MenuItem {
            text: qsTr("Full")
            value: 1
        },
        MenuItem {
            text: qsTr("Limited")
            value: 2
        }
    ]

    readonly property list<MenuItem> projectionItems: [
        MenuItem {
            text: qsTr("Extend")
            value: "extend"
        },
        MenuItem {
            text: qsTr("Duplicate")
            value: "duplicate"
        },
        MenuItem {
            text: qsTr("Single screen")
            value: "single"
        }
    ]

    property var primaryItems: []
    property var mirrorItemsByOutput: ({})
    property var lockMonitorItems: []
    property string lockMonitor: "primary"

    readonly property string lockMonitorLabel: root.lockMonitor === "primary" ? qsTr("Primary display") : root.lockMonitor

    property Process lockMonitorProc: Process {
        id: lockMonitorProc

        command: ["kreadconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var name = text.trim();
                if (name.length > 0)
                    root.lockMonitor = name;
            }
        }
    }

    function projectionItem(): MenuItem {
        const value = Displays.projectionMode();
        return root.projectionItems.find(item => item.value === value) ?? null;
    }

    function targetDpi(diagonalInches: real): real {
        const distance = Math.max(30, 40 + 2.2 * (diagonalInches - 13.5));
        return 96 * 63 / distance;
    }

    /// A scale or rotation the menu does not list leaves `active` empty on purpose: the
    /// button then shows what the screen really is instead of the nearest preset.
    function scaleItem(output: var): MenuItem {
        const value = String(output.scale);
        return root.scaleItems.find(item => item.value === value) ?? null;
    }

    function rotationItem(output: var): MenuItem {
        return root.rotationItems.find(item => item.value === output.rotation) ?? null;
    }

    function currentMode(output: var): var {
        return Displays.modesFor(output).find(mode => String(mode.id) === String(output.currentModeId)) ?? null;
    }

    function currentModeLabel(output: var): string {
        const mode = root.currentMode(output);
        return mode ? Displays.modeLabel(mode) : qsTr("Unknown mode");
    }

    /// The preset the panel's own density asks for, so the interface keeps the size it has on
    /// a screen that dense instead of shrinking on a finer one. A panel that does not report
    /// its size has no recommendation to offer.
    function recommendedScaleItem(output: var): MenuItem {
        const mode = root.currentMode(output);
        const sizeMm = output?.sizeMM;
        const pixels = mode ? Math.hypot(mode.size.width, mode.size.height) : 0;
        const millimetres = sizeMm ? Math.hypot(sizeMm.width, sizeMm.height) : 0;
        if (pixels === 0 || millimetres === 0)
            return null;

        const inches = millimetres / 25.4;
        const ideal = pixels / inches / root.targetDpi(inches);
        let best = root.scaleItems[0];
        for (let i = 1; i < root.scaleItems.length; i++) {
            const candidate = root.scaleItems[i];
            if (Math.abs(Number(candidate.value) - ideal) < Math.abs(Number(best.value) - ideal))
                best = candidate;
        }
        return best;
    }

    function rebuildLayoutMenuItems(): void {
        const oldPrimary = root.primaryItems;
        const oldMirror = root.mirrorItemsByOutput;
        const oldLockMonitor = root.lockMonitorItems;

        const nextPrimary = [];
        for (const output of Displays.ordered) {
            const item = layoutMenuItem.createObject(root, {
                text: output.name,
                value: output.name
            });
            if (item)
                nextPrimary.push(item);
        }

        const nextMirror = {};
        for (const output of Displays.enabled) {
            const items = [];
            const noneItem = layoutMenuItem.createObject(root, {
                text: qsTr("None"),
                value: "none"
            });
            if (noneItem)
                items.push(noneItem);
            for (const target of Displays.enabled) {
                if (target.name === output.name)
                    continue;
                const item = layoutMenuItem.createObject(root, {
                    text: target.name,
                    value: target.name
                });
                if (item)
                    items.push(item);
            }
            nextMirror[output.name] = items;
        }

        const nextLockMonitor = [];
        const primaryMonitorItem = layoutMenuItem.createObject(root, {
            text: qsTr("Primary display"),
            value: "primary"
        });
        if (primaryMonitorItem)
            nextLockMonitor.push(primaryMonitorItem);
        for (const output of Displays.ordered) {
            const item = layoutMenuItem.createObject(root, {
                text: output.name,
                value: output.name
            });
            if (item)
                nextLockMonitor.push(item);
        }

        root.primaryItems = nextPrimary;
        root.mirrorItemsByOutput = nextMirror;
        root.lockMonitorItems = nextLockMonitor;

        for (const item of oldPrimary)
            item?.destroy();
        for (const items of Object.values(oldMirror))
            for (const item of items)
                item?.destroy();
        for (const item of oldLockMonitor)
            item?.destroy();
    }

    function primaryItem(output: var): MenuItem {
        return root.primaryItems.find(item => item?.value === output?.name) ?? null;
    }

    function mirrorItemsFor(output: var): var {
        return root.mirrorItemsByOutput[output?.name] ?? [];
    }

    function mirrorItem(output: var): MenuItem {
        const value = Displays.mirrorOf(output);
        return root.mirrorItemsFor(output).find(item => item?.value === value) ?? null;
    }

    function lockMonitorItem(): MenuItem {
        return root.lockMonitorItems.find(item => item?.value === root.lockMonitor) ?? null;
    }

    Component.onCompleted: {
        Displays.refresh();
        root.rebuildLayoutMenuItems();
    }

    title: qsTr("Displays")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Connections {
            function onOutputsChanged(): void {
                root.rebuildLayoutMenuItems();
            }

            target: Displays
        }

        Component {
            id: layoutMenuItem

            MenuItem {}
        }

        StyledText {
            Layout.fillWidth: true
            visible: !Displays.available
            text: qsTr("Screen settings need Plasma's kscreen package. Install it to manage displays here.")
            color: Colours.palette.m3onSurfaceVariant
            font: NexusStyle.secondaryFont
            wrapMode: Text.Wrap
        }

        SettingsSection {
            visible: Displays.enabled.length > 1
            title: qsTr("Layout")

            SelectRow {
                label: qsTr("Projection")
                subtext: qsTr("Extend the desktop, show the same picture on every screen, or use one screen")
                menuItems: root.projectionItems
                active: root.projectionItem()
                fallbackText: qsTr("Extend")
                onSelected: item => Displays.setProjection(item.value)
            }

            SelectRow {
                label: qsTr("Lock screen display")
                subtext: qsTr("Show the lock screen on one screen and leave the others frosted")
                menuItems: root.lockMonitorItems
                active: root.lockMonitorItem()
                fallbackText: root.lockMonitorLabel
                onSelected: item => {
                    root.lockMonitor = item.value;
                    Quickshell.execDetached(["kwriteconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay", item.value]);
                }
            }

            ToggleRow {
                text: qsTr("Remember window locations")
                subtext: qsTr("Put windows back where they were when the same screens reconnect")
                checked: GlobalConfig.general.rememberWindowLocations
                onToggled: GlobalConfig.general.rememberWindowLocations = checked
            }

            ToggleRow {
                text: qsTr("Minimize windows on disconnect")
                subtext: qsTr("Hide windows that were on a screen when that screen goes away")
                checked: GlobalConfig.general.minimizeOnMonitorDisconnect
                onToggled: GlobalConfig.general.minimizeOnMonitorDisconnect = checked
            }
        }

        Repeater {
            model: Displays.connected

            delegate: SettingsSection {
                id: outputSection

                required property var modelData
                required property int index

                readonly property var output: outputSection.modelData

                Layout.fillWidth: true
                firstGroup: index === 0
                title: outputSection.output.enabled ? outputSection.output.name : qsTr("%1 (off)").arg(outputSection.output.name)

                action: SectionAction {
                    text: qsTr("Identify")
                    onClicked: Displays.identifyOutput(outputSection.output.name)
                }

                ToggleRow {
                    text: qsTr("Enabled")
                    subtext: Displays.enabled.length > 1 || !outputSection.output.enabled ? qsTr("Drives a picture for this screen") : qsTr("The last enabled screen has to stay on")
                    checked: outputSection.output.enabled
                    enabled: Displays.enabled.length > 1 || !outputSection.output.enabled
                    onToggled: Displays.setEnabled(outputSection.output.name, checked)
                }

                NavRow {
                    icon: "aspect_ratio"
                    label: qsTr("Resolution & refresh rate")
                    status: root.currentModeLabel(outputSection.output)
                    onClicked: {
                        root.nState.selectedOutput = outputSection.output.name;
                        root.nState.openSubPage("displayModes");
                    }
                }

                SelectRow {
                    label: qsTr("Scale")
                    subtext: qsTr("How large everything is drawn")
                    menuItems: root.scaleItems
                    active: root.scaleItem(outputSection.output)
                    recommended: root.recommendedScaleItem(outputSection.output)
                    fallbackText: `${Math.round(outputSection.output.scale * 100)}%`
                    onSelected: item => Displays.setScale(outputSection.output.name, Number(item.value))
                }

                SelectRow {
                    label: qsTr("Rotation")
                    subtext: qsTr("Turn the picture to match how the screen stands")
                    menuItems: root.rotationItems
                    active: root.rotationItem(outputSection.output)
                    fallbackText: Displays.rotationName(outputSection.output.rotation)
                    last: !Displays.supportsHdr(outputSection.output)
                    onSelected: item => Displays.setRotation(outputSection.output.name, item.value)
                }

                ToggleRow {
                    visible: Displays.supportsHdr(outputSection.output)
                    text: qsTr("HDR")
                    subtext: qsTr("High dynamic range, and the wide color gamut that goes with it")
                    checked: outputSection.output.hdr
                    onToggled: Displays.setHdr(outputSection.output.name, checked)
                }

                SelectRow {
                    visible: Displays.enabled.length > 1
                    label: qsTr("Primary display")
                    subtext: qsTr("Where new windows and the shell open by default")
                    menuItems: root.primaryItems
                    active: root.primaryItem(outputSection.output)
                    fallbackText: outputSection.output.name
                    onSelected: item => Displays.setPrimary(item.value)
                }

                SelectRow {
                    visible: Displays.enabled.length > 1
                    label: qsTr("Mirror")
                    subtext: qsTr("Show the same picture as another screen")
                    menuItems: root.mirrorItemsFor(outputSection.output)
                    active: root.mirrorItem(outputSection.output)
                    fallbackText: qsTr("None")
                    onSelected: item => Displays.setMirror(outputSection.output.name, item.value)
                }

                SelectRow {
                    visible: Displays.supportsVrr(outputSection.output)
                    label: qsTr("Variable refresh rate")
                    subtext: qsTr("Follow the game's frame rate instead of a fixed refresh")
                    menuItems: root.vrrItems
                    active: root.vrrItems.find(item => item.value === outputSection.output.vrrPolicy) ?? null
                    fallbackText: Displays.vrrName(outputSection.output)
                    onSelected: item => Displays.setVrr(outputSection.output.name, item.value)
                }

                SelectRow {
                    visible: Displays.supportsRgbRange(outputSection.output)
                    label: qsTr("RGB range")
                    subtext: qsTr("Automatic, full or limited color levels")
                    menuItems: root.rgbRangeItems
                    active: root.rgbRangeItems.find(item => item.value === outputSection.output.rgbRange) ?? null
                    fallbackText: Displays.rgbRangeName(outputSection.output)
                    onSelected: item => Displays.setRgbRange(outputSection.output.name, item.value)
                }

                TextFieldRow {
                    label: qsTr("Color profile")
                    subtext: qsTr("Path to an ICC profile, or empty to use the display default")
                    placeholderText: qsTr("None")
                    value: Displays.iccProfileFor(outputSection.output)
                    onEditingFinished: text => Displays.setIccProfile(outputSection.output.name, text)
                }
            }
        }

        SettingsSection {
            title: qsTr("Input")

            NavRow {
                icon: "mouse"
                label: qsTr("Mouse & touchpad")
                status: qsTr("Speed, tap to click, natural scrolling")
                onClicked: Launch.kcm("kcm_touchpad")
            }

            NavRow {
                icon: "keyboard"
                label: qsTr("Keyboard")
                status: qsTr("Repeat rate, layouts, advanced settings")
                onClicked: Launch.kcm("kcm_keyboard")
            }
        }
    }
}
