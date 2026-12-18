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

    readonly property var rows: [
        { name: "greeter", source: "Greeter.qml" },
        settingsRow("greetercontext", qsTr("Greeter settings"), "barGreeter", "greeter"),
        { name: "activewindow", source: "Greeter.qml", previewKey: "greeter" },
        { name: "network", source: "Network.qml", props: ({ popouts: root.popouts, view: "wireless" }) },
        { name: "ethernet", source: "Network.qml", previewKey: "network", props: ({ popouts: root.popouts, view: "ethernet" }) },
        { name: "wirelesspassword", source: "WirelessPassword.qml", previewKey: "wirelessPassword" },
        { name: "bluetooth", source: "Bluetooth.qml" },
        { name: "clock", source: "clock/ClockPopout.qml", props: ({}) },
        settingsRow("clockcontext", qsTr("Clock settings"), "barClock", "clock"),
        { name: "appmenu", source: "AppMenu.qml" },
        settingsRow("appmenucontext", qsTr("App menu settings"), "barAppMenu", ""),
        settingsRow("osiconcontext", qsTr("Launcher settings"), "launcher", ""),
        settingsRow("statusiconscontext", qsTr("Status icons settings"), "barStatusIcons", ""),
        { name: "battery", source: "Battery.qml" },
        { name: "peripheralBattery", source: "PeripheralBattery.qml", fillsSidebar: true, props: ({}) },
        { name: "github", source: "Github.qml" },
        { name: "media", source: "Media.qml" },
        { name: "weather", source: "Weather.qml" },
        { name: "performance", source: "Performance.qml" },
        { name: "shortcuts", source: "Shortcuts.qml", props: ({ popouts: root.popouts, visibilities: root.visibilities }) },
        { name: "screencapture", source: "ScreenCapture.qml", props: ({ popouts: root.popouts, visibilities: root.visibilities }) },
        { name: "keepawake", source: "KeepAwake.qml" },
        { name: "updateIndicator", source: "Updates.qml" },
        { name: "audio", source: "Audio.qml", minScale: 0.9 },
        { name: "privacy", source: "Privacy.qml" },
        { name: "nightlight", source: "NightLight.qml" },
        { name: "kblayout", source: "kblayout/KbLayout.qml" },
        { name: "lockstatus", source: "LockStatus.qml", previewKey: "lockStatus" },
        { name: "notifications", source: "Notifications.qml" },
        { name: "clipboard", source: "../../clipboard/Content.qml" },
        { name: "dockhover", source: "DockHover.qml", previewKey: "dock" },
        { name: "dockcontext", source: "DockContext.qml", previewKey: "dock", isContext: true },
        settingsRow("workspacescontext", qsTr("Workspaces settings"), "barWorkspaces", ""),
        { name: "trayOverflow", source: "TrayOverflow.qml", previewKey: "tray", contentMargin: Tokens.padding.small, fadeType: Anim.DefaultSpatial },
        { name: "trayicons", source: "TrayIcons.qml", previewKey: "tray", isContext: true },
        settingsRow("githubcontext", qsTr("GitHub settings"), "barGithub", ""),
        settingsRow("mediacontext", qsTr("Media settings"), "barMedia", ""),
        settingsRow("performancecontext", qsTr("Performance settings"), "barPerformance", ""),
        settingsRow("weathercontext", qsTr("Weather settings"), "barWeather", ""),
        settingsRow("screencapturecontext", qsTr("Screen Capture settings"), "barScreenCapture", ""),
        { name: "keepawakemenu", source: "KeepAwakeMenu.qml", previewKey: "keepawake", isContext: true },
        { name: "keepawakeexpiry", source: "KeepAwakeExpiry.qml", previewKey: "keepawake", isContext: true },
        settingsRow("keepawakecontext", qsTr("Keep Awake settings"), "barKeepAwake", "keepawake"),
        settingsRow("dockbgcontext", qsTr("Dock settings"), "dockPanel", ""),
        contextRow("elementscontext", qsTr("Elements & Modules"), "taskbarElements", "", false)
    ]

    readonly property list<var> entries: rows.map(row => Object.assign({
        previewKey: row.name,
        isContext: false,
        minScale: 0.1,
        contentMargin: NaN,
        fadeType: Anim.SlowEffects,
        fillsSidebar: false,
        props: ({ popouts: root.popouts })
    }, row))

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

    // The settings cards are the same shape: a context popout over
    // BarComponentContext.qml, labelled for one bar component. The label is passed
    // in at the call site so lupdate still sees a qsTr literal.
    function contextRow(name: string, label: string, subPage: string, previewKey: string, elementsLink: bool): var {
        return {
            name: name,
            source: "BarComponentContext.qml",
            isContext: true,
            previewKey: previewKey !== "" ? previewKey : name,
            props: ({
                popouts: root.popouts,
                label: label,
                subPage: subPage,
                secondLabel: elementsLink ? qsTr("Elements & Modules") : "",
                secondSubPage: elementsLink ? "taskbarElements" : ""
            })
        };
    }

    function settingsRow(name: string, label: string, subPage: string, previewKey: string): var {
        return contextRow(name, label, subPage, previewKey, true);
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

        // ScriptModel keeps unchanged rows when a retranslation rebuilds entries.
        Repeater {
            model: ScriptModel {
                values: root.entries
            }

            Popout {
                required property var modelData

                name: modelData.name
                popoutSource: modelData.source
                previewKey: modelData.previewKey
                isContext: modelData.isContext
                minScale: modelData.minScale
                contentMargin: modelData.contentMargin
                fadeType: modelData.fadeType
                fillsSidebar: modelData.fillsSidebar
                popoutProps: modelData.props
            }
        }

        Repeater {
            model: ScriptModel {
                values: QsServices.BarWidgetRegistry.widgets.filter(widget => widget.popoutUrl)
            }

            Popout {
                required property var modelData

                name: modelData.id
                previewKey: modelData.id
                popoutSource: modelData.popoutUrl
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
                        if (root.popouts.hasCurrent && trayMenu.shouldBeActive)
                            trayMenu.reloadPopout();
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
        // The peripheral battery joins the sidebar: while the sidebar is open
        // it takes the sidebar's width instead of the width its labels need.
        property bool fillsSidebar: false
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
        property bool _completed: false
        property bool _propsDirty: false

        readonly property bool hasPopoutSource: popout.popoutSource.toString() !== ""

        function applyProps(props: var): void {
            if (!popout.item || !props)
                return;

            for (const name in props)
                if (popout.item.hasOwnProperty(name))
                    popout.item[name] = props[name];
        }

        function loadPopout(): void {
            if (popout.hasPopoutSource)
                popout.setSource(popout.popoutSource, popout.popoutProps);
        }

        function reloadPopout(): void {
            popout._propsDirty = false;
            popout.source = "";
            popout.loadPopout();
        }

        anchors.centerIn: parent

        opacity: 0
        active: false
        layer.enabled: popout.opacity > 0 && popout.opacity < 1

        Component.onCompleted: {
            popout._completed = true;
            popout.loadPopout();
        }

        onItemChanged: {
            if (popout.item) {
                root.applyPopoutContext(popout.item);
                popout._propsDirty = false;
            } else if (popout._propsDirty) {
                popout._propsDirty = false;
                popout.loadPopout();
            }
        }

        onPopoutPropsChanged: {
            if (!popout._completed || !popout.hasPopoutSource)
                return;

            if (popout.item) {
                popout.applyProps(popout.popoutProps);
                popout._propsDirty = true;
            } else {
                popout.loadPopout();
            }
        }

        onPopoutSourceChanged: {
            if (popout._completed && popout.hasPopoutSource)
                popout.loadPopout();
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

        // Binding evaluates value even while when is false, hence item?.
        Binding {
            when: popout.fillsSidebar && popout.item !== null
            target: popout.item
            property: "width"
            value: popout.sidebarOpen ? Math.max(0, QsServices.Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) - root.framePadding) : (popout.item?.implicitWidth ?? 0)
        }
    }
}
