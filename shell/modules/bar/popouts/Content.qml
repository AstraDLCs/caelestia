pragma ComponentBehavior: Bound

import "./kblayout"
import "./clock"
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Caelestia.Config
import qs.components
import qs.services as QsServices

Item {
    id: root

    required property PopoutState popouts
    required property DrawerVisibilities visibilities
    readonly property Popout currentPopout: content.children.find(c => c.shouldBeActive) ?? null
    readonly property Item current: currentPopout?.item ?? null
    readonly property bool currentIsContext: currentPopout?.isContext ?? false
    readonly property bool currentOwnsSurface: currentPopout?.item?.popoutOwnSurface ?? false

    // A popout can ask for a tighter frame than the default: the hidden-icons box is
    // a grid of glyphs, and needs less room around it than a panel of text does. It is
    // read from the entry and not from the item it loads, because the frame is laid out
    // before there is an item: asked once the item existed, the box opened at a panel's
    // margin and shrank to its own while it was still animating in.
    readonly property real popoutMargin: {
        const declared = currentPopout?.contentMargin ?? NaN;
        return isNaN(declared) ? (currentPopout?.item?.popoutMargin ?? Tokens.padding.large) : declared;
    }
    readonly property real contentMargin: root.popoutMargin * (currentPopout?.scaleOffset ?? 1.0)
    readonly property real framePadding: root.contentMargin * 2
    readonly property real availableWidth: Math.max(0, ((QsWindow.window as QsWindow)?.screen?.width ?? 0) - contentMargin * 2 - root.framePadding)
    readonly property real availableHeight: Math.max(0, ((QsWindow.window as QsWindow)?.screen?.height ?? 0) - contentMargin * 2 - root.framePadding)

    function applyPopoutContext(popout: var): void {
        if (!popout)
            return;

        const context = {
            popouts: root.popouts,
            visibilities: root.visibilities
        };

        for (const name in context)
            if (popout.hasOwnProperty(name))
                popout[name] = context[name];
    }

    implicitWidth: Math.min(((currentPopout?.item?.width || currentPopout?.implicitWidth) ?? 0) + root.framePadding, availableWidth)
    implicitHeight: Math.min(((currentPopout?.item?.height || currentPopout?.implicitHeight) ?? 0) + root.framePadding, availableHeight)

    Flickable {
        id: viewport

        anchors.fill: parent
        anchors.margins: root.contentMargin

        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: Math.max(height, content.implicitHeight)

        Item {
            id: content

            width: viewport.width
            height: Math.max(viewport.height, implicitHeight)
            implicitHeight: currentPopout?.item?.implicitHeight ?? 0

        Popout {
            name: "greeter"
            previewKey: "greeter"
            popoutSource: "Greeter.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "greetercontext"
            isContext: true
            previewKey: "greeter"
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Greeter settings"),
                    subPage: "barGreeter",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "activewindow"
            previewKey: "greeter"
            popoutSource: "Greeter.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            id: networkPopout

            name: "network"
            popoutSource: "Network.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    view: "wireless"
                })
        }

        Popout {
            name: "ethernet"
            previewKey: "network"
            popoutSource: "Network.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    view: "ethernet"
                })
        }

        Popout {
            id: passwordPopout

            name: "wirelesspassword"
            previewKey: "network"
            popoutSource: "WirelessPassword.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "bluetooth"
            popoutSource: "Bluetooth.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "clock"
            popoutSource: "clock/ClockPopout.qml"
        }

        Popout {
            name: "clockcontext"
            isContext: true
            previewKey: "clock"
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Clock settings"),
                    subPage: "barClock",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "appmenu"
            popoutSource: "AppMenu.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "appmenucontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("App menu settings"),
                    subPage: "barAppMenu",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "osiconcontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Launcher settings"),
                    subPage: "launcher",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "statusiconscontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Status icons settings"),
                    subPage: "barStatusIcons",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "battery"
            popoutSource: "Battery.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            id: peripheralBatteryPopout

            name: "peripheralBattery"
            popoutSource: "PeripheralBattery.qml"

            Binding {
                when: peripheralBatteryPopout.item !== null
                target: peripheralBatteryPopout.item
                property: "width"
                value: peripheralBatteryPopout.sidebarOpen ? Math.max(0, QsServices.Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) - root.framePadding) : peripheralBatteryPopout.item.implicitWidth
            }
        }

        Popout {
            name: "github"
            popoutSource: "Github.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "media"
            popoutSource: "Media.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "weather"
            popoutSource: "Weather.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "performance"
            popoutSource: "Performance.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "shortcuts"
            popoutSource: "Shortcuts.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    visibilities: root.visibilities
                })
        }

        Popout {
            name: "screencapture"
            popoutSource: "ScreenCapture.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    visibilities: root.visibilities
                })
        }

        Popout {
            name: "keepawake"
            popoutSource: "KeepAwake.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "updateIndicator"
            popoutSource: "Updates.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "audio"
            minScale: 0.9
            popoutSource: "Audio.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "privacy"
            popoutSource: "Privacy.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "nightlight"
            popoutSource: "NightLight.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "kblayout"
            popoutSource: "kblayout/KbLayout.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "lockstatus"
            previewKey: "lockStatus"
            popoutSource: "LockStatus.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "notifications"
            popoutSource: "Notifications.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "clipboard"
            popoutSource: "../../clipboard/Content.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "dockhover"
            previewKey: "dock"
            popoutSource: "DockHover.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "dockcontext"
            isContext: true
            previewKey: "dock"
            popoutSource: "DockContext.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "workspacescontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Workspaces settings"),
                    subPage: "barWorkspaces",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "trayOverflow"
            previewKey: "tray"
            contentMargin: Tokens.padding.small
            fadeType: Anim.DefaultSpatial
            popoutSource: "TrayOverflow.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "trayicons"
            previewKey: "tray"
            isContext: true
            popoutSource: "TrayIcons.qml"
            popoutProps: ({ popouts: root.popouts })
        }

        Popout {
            name: "githubcontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("GitHub settings"),
                    subPage: "barGithub",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "mediacontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Media settings"),
                    subPage: "barMedia",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "performancecontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Performance settings"),
                    subPage: "barPerformance",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }
        Popout {
            name: "weathercontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Weather settings"),
                    subPage: "barWeather",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }
        Popout {
            name: "screencapturecontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Screen Capture settings"),
                    subPage: "barScreenCapture",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }
        Popout {
            name: "keepawakemenu"
            isContext: true
            previewKey: "keepawake"
            popoutSource: "KeepAwakeMenu.qml"
            popoutProps: ({ popouts: root.popouts })
        }
        Popout {
            name: "keepawakeexpiry"
            isContext: true
            previewKey: "keepawake"
            popoutSource: "KeepAwakeExpiry.qml"
            popoutProps: ({ popouts: root.popouts })
        }
        Popout {
            name: "keepawakecontext"
            isContext: true
            previewKey: "keepawake"
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Keep Awake settings"),
                    subPage: "barKeepAwake",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "dockbgcontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Dock settings"),
                    subPage: "dockPanel",
                    secondLabel: qsTr("Elements & Modules"),
                    secondSubPage: "taskbarElements"
                })
        }

        Popout {
            name: "elementscontext"
            isContext: true
            popoutSource: "BarComponentContext.qml"
            popoutProps: ({
                    popouts: root.popouts,
                    label: qsTr("Elements & Modules"),
                    subPage: "taskbarElements"
                })
        }

        Repeater {
            model: ScriptModel {
                values: QsServices.BarWidgetRegistry.widgets.filter(widget => widget.popoutUrl)
            }

            Popout {
                required property var modelData

                name: modelData.id
                previewKey: modelData.id
                source: modelData.popoutUrl

                onItemChanged: root.applyPopoutContext(item)
            }
        }

        Repeater {
            model: ScriptModel {
                values: QsServices.TrayRegistry.liveItems.filter(item => item.hasMenu)
            }

            Popout {
                id: trayMenu

                required property SystemTrayItem modelData

                name: QsServices.TrayRegistry.popoutNameOf(modelData)
                previewKey: "trayMenu"
                // The outgoing menu keeps its Loader alive until the fade ends;
                // hide it instead so it cannot draw over the incoming one.
                visible: shouldBeActive
                popoutSource: "TrayMenu.qml"
                popoutProps: ({ popouts: root.popouts, trayItem: trayMenu.modelData.menu }) // qmllint disable unresolved-type

                Connections {
                    function onHasCurrentChanged(): void {
                        if (root.popouts.hasCurrent && trayMenu.shouldBeActive) {
                            trayMenu.source = "";
                            trayMenu.setSource(trayMenu.popoutSource, trayMenu.popoutProps);
                        }
                    }

                    target: root.popouts
                }
            }
        }
    }
    }

    component Popout: Loader {
        id: popout

        required property string name
        property bool isContext: false
        property string previewKey: name
        property real minScale: 0.1
        // Frame policy belongs to the entry: the frame around a popout is laid out before
        // the popout's item exists, so an item cannot answer for the room it needs in
        // time. Left unset, the item's own answer is used.
        property real contentMargin: NaN
        property int fadeType: Anim.SlowEffects
        readonly property bool shouldBeActive: root.popouts.currentName === name

        readonly property real masterScale: !isNaN(GlobalConfig.bar.previewScale) ? GlobalConfig.bar.previewScale : 1.0
        readonly property real elementOffset: GlobalConfig.bar.perElementPreviewScale ? (!isNaN(GlobalConfig.bar.previewScales[previewKey]) ? GlobalConfig.bar.previewScales[previewKey] : 0.0) : 0.0
        readonly property real barScaleOffset: GlobalConfig.bar.previewScaleWithBar ? (!isNaN(GlobalConfig.bar.scale) ? GlobalConfig.bar.scale : 1.0) : 1.0
        readonly property real scaleOffset: Math.max(minScale, (masterScale + elementOffset) * barScaleOffset)
        readonly property real elementFontOffset: GlobalConfig.bar.perElementFontScale ? (!isNaN(GlobalConfig.bar.previewFontScales[previewKey]) ? GlobalConfig.bar.previewFontScales[previewKey] : 0.0) : 0.0
        readonly property real fontScale: Math.max(0.1, scaleOffset + (!isNaN(GlobalConfig.bar.fontScaleOffset) ? GlobalConfig.bar.fontScaleOffset : 0.0) + elementFontOffset)
        readonly property bool sidebarOpen: root.popouts.sidebarOpen && root.popouts.isHorizontal

        property url popoutSource
        property var popoutProps: ({})

        anchors.centerIn: parent

        opacity: 0
        active: false
        layer.enabled: popout.opacity > 0 && popout.opacity < 1

        Component.onCompleted: {
            if (popout.popoutSource.toString() !== "")
                popout.setSource(popout.popoutSource, popout.popoutProps);
        }

        onStatusChanged: {
            if (popout.status === Loader.Error)
                console.warn(`Bar popout "${popout.name}" failed to load from ${popout.source}`);
        }

        states: State {
            name: "active"
            when: popout.shouldBeActive

            PropertyChanges {
                popout.active: true
                popout.opacity: 1
            }
        }

        transitions: [
            Transition {
                from: "active"
                to: ""

                SequentialAnimation {
                    Anim {
                        property: "opacity"
                        type: Anim.DefaultEffects
                    }
                    PropertyAction {
                        property: "active"
                    }
                }
            },
            Transition {
                from: ""
                to: "active"

                SequentialAnimation {
                    PropertyAction {
                        property: "active"
                    }
                    Anim {
                        property: "opacity"
                        type: popout.fadeType
                    }
                }
            }
        ]

        Binding {
            when: popout.item !== null
            target: popout.item
            property: "scaleOffset"
            value: popout.scaleOffset
        }

        Binding {
            when: popout.item !== null
            target: popout.item
            property: "fontScale"
            value: popout.fontScale
        }

        Binding {
            when: popout.item !== null
            target: popout.item
            property: "_isSidebarOpen"
            value: popout.sidebarOpen
        }
    }
}
