pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> positionItems: [
        MenuItem {
            property string value: "top"

            text: qsTr("Top")
        },
        MenuItem {
            property string value: "bottom"

            text: qsTr("Bottom")
        },
        MenuItem {
            property string value: "left"

            text: qsTr("Left")
        },
        MenuItem {
            property string value: "right"

            text: qsTr("Right")
        }
    ]

    readonly property list<MenuItem> useGlobalItems: [
        MenuItem {
            text: qsTr("Global position")
            activeText: root.itemForPosition(GlobalConfig.bar.position).activeText
        }
    ]

    readonly property list<ShellScreen> perMonitorRows: {
        if (Screens.screens.length > 1)
            return Screens.screens;
        return Screens.screens.filter(s => {
            const bar = GlobalConfig.forScreen(s.name).bar;
            return bar.overrides.includes("position") || bar.overrides.includes("excludedScreens");
        });
    }

    function itemForPosition(pos: string): MenuItem {
        for (let i = 0; i < root.positionItems.length; i++) {
            if (root.positionItems[i].value === pos)
                return root.positionItems[i];
        }
        return root.positionItems[0];
    }

    function resetScreenPositionOverrides(): void {
        for (let i = 0; i < Quickshell.screens.length; i++)
            GlobalConfig.forScreen(Quickshell.screens[i].name).bar.resetOption("position");
    }

    function sameStringList(a: var, b: var): bool {
        if (a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i])
                return false;
        }
        return true;
    }

    function barShownOn(screenName: string): bool {
        return !Strings.testRegexList(GlobalConfig.forScreen(screenName).bar.excludedScreens, screenName);
    }

    // excludedScreens is the shell's own source of truth for bar visibility.
    // The switch writes a per-screen override, so toggling one monitor leaves
    // the global list and every other monitor untouched.
    function setBarShownOn(screenName: string, shown: bool): void {
        const config = GlobalConfig.forScreen(screenName).bar;
        if (root.barShownOn(screenName) === shown)
            return;

        const globalList = GlobalConfig.bar.excludedScreens ?? [];
        const list = Array.from(globalList).filter(pattern => !Strings.testRegex(pattern, screenName));
        if (!shown)
            list.push(screenName);

        if (root.sameStringList(list, globalList))
            config.resetOption("excludedScreens");
        else
            config.excludedScreens = list;
    }

    title: qsTr("Taskbar")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Behavior")

            ToggleRow {
                text: qsTr("Persistent")
                subtext: qsTr("Keep the bar visible at all times")
                reset: ({ node: GlobalConfig.bar, setting: "persistent" })
                checked: GlobalConfig.bar.persistent
                onToggled: GlobalConfig.bar.persistent = checked
            }

            ToggleRow {
                text: qsTr("Island mode")
                subtext: qsTr("Detach the bar from screen edges into a floating island pill")
                reset: ({ node: GlobalConfig.bar, setting: "islands" })
                checked: GlobalConfig.bar.islands
                onToggled: GlobalConfig.bar.islands = checked
            }

            SliderRow {
                label: qsTr("Widget background opacity")
                valueLabel: Math.round(value * 100) + "%"
                value: GlobalConfig.bar.widgetBackgroundOpacity
                onMoved: value => GlobalConfig.bar.widgetBackgroundOpacity = value
            }

            ToggleRow {
                text: qsTr("Rounded rectangle widgets")
                subtext: qsTr("Use rounded rectangles instead of pill shapes for bar widget containers")
                reset: ({ node: GlobalConfig.bar, setting: "roundedWidgets" })
                checked: GlobalConfig.bar.roundedWidgets
                onToggled: GlobalConfig.bar.roundedWidgets = checked
            }

            ToggleRow {
                text: qsTr("Dodge windows")
                subtext: qsTr("Retract the bar while a window covers it, and let windows sit underneath")
                enabled: GlobalConfig.bar.persistent
                reset: ({ node: GlobalConfig.bar, setting: "dodgeWindows" })
                checked: GlobalConfig.bar.dodgeWindows
                onToggled: GlobalConfig.bar.dodgeWindows = checked
            }

            ToggleRow {
                text: qsTr("Dodge focused window only")
                subtext: qsTr("Ignore background windows over the bar, and dodge only what you are using")
                enabled: GlobalConfig.bar.persistent && GlobalConfig.bar.dodgeWindows
                reset: ({ node: GlobalConfig.bar, setting: "dodgeFocusedOnly" })
                checked: GlobalConfig.bar.dodgeFocusedOnly
                onToggled: GlobalConfig.bar.dodgeFocusedOnly = checked
            }

            SelectRow {
                Layout.fillWidth: true
                label: qsTr("Screen edge")
                subtext: qsTr("Screen edge to place the bar on")
                active: root.itemForPosition(GlobalConfig.bar.position)
                menuItems: root.positionItems
                onSelected: item => {
                    GlobalConfig.bar.position = item.value;
                    root.resetScreenPositionOverrides();
                }
            }

            ToggleRow {
                text: qsTr("Show on hover")
                subtext: enabled ? qsTr("Reveal the bar when the cursor reaches the screen edge") : qsTr("Not used while the bar is persistent")
                enabled: !GlobalConfig.bar.persistent
                reset: ({ node: GlobalConfig.bar, setting: "showOnHover" })
                checked: GlobalConfig.bar.showOnHover
                onToggled: GlobalConfig.bar.showOnHover = checked
            }
        }

        SettingsSection {
            title: qsTr("Per-monitor position")
            visible: root.perMonitorRows.length > 0

            Repeater {
                id: perMonitorRepeater

                model: root.perMonitorRows

                SelectRow {
                    required property var modelData
                    required property int index

                    readonly property var screenConfig: GlobalConfig.forScreen(modelData.name)
                    readonly property bool hasOverride: screenConfig.bar.overrides.includes("position")
                    readonly property bool barShown: !Strings.testRegexList(screenConfig.bar.excludedScreens, modelData.name)

                    first: index === 0
                    last: index === perMonitorRepeater.count - 1
                    Layout.fillWidth: true
                    label: modelData.name
                    subtext: hasOverride ? qsTr("Overridden for this monitor") : qsTr("Using global position")
                    active: root.itemForPosition(screenConfig.bar.position)
                    menuItems: hasOverride ? root.positionItems.concat(root.useGlobalItems) : root.positionItems
                    switchVisible: true
                    switchChecked: barShown
                    switchAccessibleName: qsTr("Taskbar")
                    onSwitchToggled: checked => root.setBarShownOn(modelData.name, checked)
                    onSelected: item => {
                        if (item === root.useGlobalItems[0])
                            screenConfig.bar.resetOption("position");
                        else
                            screenConfig.bar.position = item.value;
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Scaling")

            StepperRow {
                label: qsTr("Bar scale")
                subtext: qsTr("Scales taskbar thickness and component sizing")
                reset: ({ node: GlobalConfig.bar, setting: "scale" })
                value: GlobalConfig.bar.scale
                from: 0.6
                to: 1.6
                stepSize: 0.05
                onMoved: v => GlobalConfig.bar.scale = v
            }

            StepperRow {
                label: qsTr("Preview scale")
                subtext: qsTr("Scales taskbar hover previews")
                reset: ({ node: GlobalConfig.bar, setting: "previewScale" })
                value: GlobalConfig.bar.previewScale
                from: 0.5
                to: 1.6
                stepSize: 0.05
                onMoved: v => GlobalConfig.bar.previewScale = v
            }

            ToggleRow {
                text: qsTr("Live window previews")
                subtext: qsTr("Live thumbnails in hover, overview, and Alt+Tab. Turn this off if screen sharing or the camera in other apps freezes")
                reset: ({ node: GlobalConfig.bar, setting: "livePreviews" })
                checked: GlobalConfig.bar.livePreviews
                onToggled: GlobalConfig.bar.livePreviews = checked
            }

            ToggleRow {
                text: qsTr("Scale with bar size")
                subtext: qsTr("Multiply the preview scale with the bar scale")
                reset: ({ node: GlobalConfig.bar, setting: "previewScaleWithBar" })
                checked: GlobalConfig.bar.previewScaleWithBar
                onToggled: GlobalConfig.bar.previewScaleWithBar = checked
            }

            StepperRow {
                label: qsTr("Font scaling offset")
                subtext: qsTr("Scales the text size across taskbar popouts")
                reset: ({ node: GlobalConfig.bar, setting: "fontScaleOffset" })
                value: GlobalConfig.bar.fontScaleOffset
                from: -1.0; to: 1.0; stepSize: 0.05
                onMoved: v => GlobalConfig.bar.fontScaleOffset = v
            }

            NavRow {
                icon: "aspect_ratio"
                label: qsTr("Per-element scaling offsets")
                status: qsTr("Customize scale and font for each popout type")
                onClicked: root.nState.openSubPage("barPreviewScales")
            }
        }

        SettingsSection {
            title: qsTr("Components")

            NavRow {
                icon: "view_agenda"
                label: qsTr("Toggle & Rearrange")
                status: qsTr("Add, remove or reorder components")
                onClicked: root.nState.openSubPage("barComponents")
            }

            NavRow {
                icon: "tune"
                label: qsTr("Elements & Modules")
                status: qsTr("Workspaces, tray, status icons, clock, dock and more")
                onClicked: root.nState.openSubPage("taskbarElements")
            }
        }

        SettingsSection {
            title: qsTr("Scroll actions")

            ToggleRow {
                text: qsTr("Workspaces")
                subtext: qsTr("Scroll over the workspace indicator to switch workspaces")
                reset: ({ node: GlobalConfig.bar.scrollActions, setting: "workspaces" })
                checked: GlobalConfig.bar.scrollActions.workspaces
                onToggled: GlobalConfig.bar.scrollActions.workspaces = checked
            }

            ToggleRow {
                text: qsTr("Volume")
                subtext: qsTr("Scroll on the half of the bar that adjusts volume")
                reset: ({ node: GlobalConfig.bar.scrollActions, setting: "volume" })
                checked: GlobalConfig.bar.scrollActions.volume
                onToggled: GlobalConfig.bar.scrollActions.volume = checked
            }

            ToggleRow {
                text: qsTr("Brightness")
                subtext: qsTr("Scroll on the half of the bar that adjusts brightness")
                reset: ({ node: GlobalConfig.bar.scrollActions, setting: "brightness" })
                checked: GlobalConfig.bar.scrollActions.brightness
                onToggled: GlobalConfig.bar.scrollActions.brightness = checked
            }

            ToggleRow {
                text: qsTr("Swap volume and brightness sides")
                subtext: qsTr("Put brightness where volume normally scrolls, and volume on the other half")
                reset: ({ node: GlobalConfig.bar.scrollActions, setting: "invertSides" })
                checked: GlobalConfig.bar.scrollActions.invertSides
                onToggled: GlobalConfig.bar.scrollActions.invertSides = checked
            }
        }
    }
}
