pragma ComponentBehavior: Bound

import "../drawers/blur" as Blur
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Blobs
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    StyledWindow {
        id: win

        required property ShellScreen modelData
        readonly property var drawerVisibilities: Visibilities.screens.get(Kwin.monitorFor(modelData)) ?? Visibilities.screens.get(modelData.name)
        readonly property bool isOverviewOpen: drawerVisibilities ? drawerVisibilities.overview : false
        // The desktop stays mapped while the shell still draws on it above a fullscreen window.
        readonly property bool drawsOverFullscreen: isOverviewOpen || ContextMenuStore.editMode || desktopIcons.renameActive
        readonly property bool widgetsActive: !Config.background.onlyRunWidgetsWhenVisible || drawsOverFullscreen || !Kwin.windowHidesDesktopWidgets(modelData.name, false)
        readonly property bool wallpaperUp: wallpaper.item?.shown ?? false
        property bool wallpaperHasBeenUp: false
        property int widgetUpdateTrigger: 0

        readonly property var widgetRegions: {
            widgetUpdateTrigger;
            const list = [];
            for (let i = 0; i < bgWidgetsRepeater.count; i++) {
                const loader = bgWidgetsRepeater.itemAt(i);
                const wItem = loader?.item;
                if (!wItem)
                    continue;
                const r = wItem.inputRegions;
                if (r && Array.isArray(r)) {
                    for (const reg of r) {
                        if (reg)
                            list.push(reg);
                    }
                } else if (wItem.inputRegion) {
                    list.push(wItem.inputRegion);
                }
            }
            return list;
        }

        function applyWidgetContext(widget: var): void {
            if (!widget)
                return;

            const context = {
                screen: win.modelData,
                modelData: win.modelData,
                background: win
            };

            for (const name in context) {
                if (widget.hasOwnProperty(name))
                    widget[name] = context[name];
            }

            if (widget.inputRegionsChanged)
                widget.inputRegionsChanged.connect(() => { win.widgetUpdateTrigger++; });
        }

        onWallpaperUpChanged: {
            if (wallpaperUp)
                wallpaperHasBeenUp = true;
        }

        screen: modelData
        name: "background"
        // Keep the desktop model alive while Quickshell releases the covered window.
        visible: drawsOverFullscreen || !GameMode.releaseGraphicsOn(modelData.name) || !Kwin.hasFullscreenOn(modelData.name)
        isDesktopWidget: true
        color: (Config.background.wallpaperEnabled && wallpaperHasBeenUp && !ContextMenuStore.editMode && !Config.background.disableQuickshellDesktop) ? "black" : "transparent"
        surfaceFormat.opaque: false
        mask: {
            if (ContextMenuStore.editMode)
                return emptyRegion;
            if (Config.background.disableQuickshellDesktop) {
                if (widgetRegions.length > 0)
                    return compositeWidgetMask;
                return emptyRegion;
            }
            return null;
        }
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        Region {
            id: emptyRegion

            width: 0
            height: 0
        }
        Region {
            id: compositeWidgetMask

            regions: win.widgetRegions
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            enabled: !Config.background.disableQuickshellDesktop
            onTapped: (eventPoint, button) => {
                if (Config.background.disableQuickshellDesktop)
                    return;
                if (desktopIcons.renameActive)
                    desktopIcons.renamingDelegate?.commitRename();
                const onEmptyDesktop = !desktopIcons.iconAt(eventPoint.position.x, eventPoint.position.y) && !ContextMenuStore.editMode;
                if (button === Qt.RightButton && onEmptyDesktop) {
                    ContextMenuStore.openDesktopContextMenu(eventPoint.position.x, eventPoint.position.y, win.modelData.name);
                } else if (button === Qt.MiddleButton && onEmptyDesktop) {
                    ContextMenuStore.toggleIcons(win.modelData.name);
                } else if (button === Qt.LeftButton) {
                    if (true) {
                        Kwin.setActiveOutputName(win.screen.name);
                    }
                }
            }
        }
        Item {
            id: behindClock

            anchors.fill: parent

            Loader {
                id: wallpaper

                asynchronous: true
                anchors.fill: parent
                active: Config.background.wallpaperEnabled && !ContextMenuStore.editMode && !Config.background.disableQuickshellDesktop
                visible: !ContextMenuStore.editMode
                sourceComponent: Wallpaper {
                    screen: win.modelData
                }
            }
        }
        Loader {
            anchors.fill: parent
            z: 2
            active: !Config.background.disableQuickshellDesktop && !ContextMenuStore.editMode && win.widgetsActive && Config.background.visualiser.enabled && (Config.background.visualiser.engine === "quickshell" || (Config.background.visualiser.engine !== "plasma" && (Config.background.wallpaperEnabled || !PlasmaWidgets.hasVisualizer)))

            sourceComponent: Visualiser {
                screen: win.modelData
            }
        }
        Loader {
            anchors.fill: parent
            z: 2.5
            active: !Config.background.disableQuickshellDesktop && !ContextMenuStore.editMode && win.widgetsActive && Config.background.musicSnowfall.enabled

            sourceComponent: MusicSnowfall {
                screen: win.modelData
            }
        }
        DesktopIcons {
            id: desktopIcons

            screenData: win.modelData
            wallpaper: behindClock
            widgetsActive: win.widgetsActive
            z: 3
        }
        Repeater {
            id: bgWidgetsRepeater

            model: BackgroundWidgetRegistry.widgetList

            Loader {
                id: bgWidgetLoader

                required property var modelData

                readonly property int revision: BackgroundWidgetRegistry.revision

                property bool reloading: false

                anchors.fill: parent
                z: modelData.z ?? 4
                active: win.widgetsActive && !reloading
                source: modelData.componentUrl ?? ""

                onItemChanged: {
                    win.applyWidgetContext(item);
                    win.widgetUpdateTrigger++;
                }
                onRevisionChanged: {
                    reloading = true;
                    Qt.callLater(() => {
                        reloading = false;
                    });
                }
            }
        }
        DesktopOverlay {
            anchors.fill: parent
            icons: desktopIcons
            z: 4096
        }
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        // KWin keeps Plasma's desktop window above the Background layer, which hides the
        // shell's desktop; Bottom stays above Plasma and below normal windows.
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: (!Config.background.disableQuickshellDesktop && desktopIcons.renameActive) ? WlrKeyboardFocus.Exclusive : (!Config.background.disableQuickshellDesktop && desktopIcons.needsKeyboard) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    }
}
