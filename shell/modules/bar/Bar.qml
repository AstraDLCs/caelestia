pragma ComponentBehavior: Bound

import "popouts" as BarPopouts
import "components"
import "components/workspaces"
import "components/performance"
import "../../services/barscroll.js" as BarScroll
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.utils
import qs.modules.bar

Item {
    id: root

    required property ShellScreen screen
    Config.screen: screen.name
    required property DrawerVisibilities visibilities
    required property BarPopouts.Wrapper popouts
    required property bool fullscreen
    property Item currentHoveredItem: null
    property Item hoveredTray: null
    property Item osIconItem: null

    readonly property int vPadding: Tokens.padding.large

    readonly property real iconSpacing: Tokens.spacing.small

    readonly property real rawScale: !isNaN(Config.bar.scale) ? Config.bar.scale : 1.0
    readonly property real barScale: rawScale < 1.0 ? Math.sqrt(Math.max(0.1, rawScale)) : rawScale
    readonly property int thickness: Math.round(Tokens.sizes.bar.innerWidth * barScale)

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"

    readonly property real leftZoneSize: isHorizontal ? leftZone.implicitWidth : leftZone.implicitHeight
    readonly property real middleZoneSize: isHorizontal ? middleZone.implicitWidth : middleZone.implicitHeight
    readonly property real rightZoneSize: isHorizontal ? rightZone.implicitWidth : rightZone.implicitHeight

    readonly property var zones: [leftZone, middleZone, rightZone]

    readonly property var statusEntries: {
        const entries = { entries: Config.bar.entries };
        return {
            left: BarWidgets.statusPillEntries(entries, "left"),
            middle: BarWidgets.statusPillEntries(entries, "middle"),
            right: BarWidgets.statusPillEntries(entries, "right")
        };
    }

    readonly property bool dropActive: TrayDrag.active && root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y)
    readonly property var dropZone: root.dropActive ? root.zoneAt(TrayDrag.pos.x, TrayDrag.pos.y) : null
    readonly property var dropSlot: root.dropZone ? root.dropZone.slotAt(TrayDrag.pos.x, TrayDrag.pos.y) : null

    function statusEntriesFor(zone: string): var {
        return root.statusEntries[zone] ?? [];
    }

    function barPoint(x: real, y: real): point {
        const scene = TrayDrag.toLocal(root.Window.window, x, y);
        return root.mapFromItem(null, scene.x, scene.y);
    }

    function zoneAt(x: real, y: real): var {
        const own = root.barPoint(x, y);
        const along = root.isHorizontal ? own.x : own.y;
        let best = null;
        let bestDist = Infinity;
        for (const zone of root.zones) {
            const origin = zone.mapToItem(root, 0, 0);
            const start = root.isHorizontal ? origin.x : origin.y;
            const size = root.isHorizontal ? zone.width : zone.height;
            if (along >= start && along <= start + size)
                return zone;
            const distance = Math.abs(along - (start + size / 2));
            if (distance < bestDist) {
                bestDist = distance;
                best = zone;
            }
        }
        return best;
    }

    function draggedRow(): string {
        if (TrayDrag.kind === "icon")
            return TrayRegistry.rowOf(TrayDrag.key);
        return TrayDrag.widgetId;
    }

    function onDragScreen(window: var): bool {
        const mine = root.Window.window;
        if (!window || !mine)
            return false;
        return !window.screen || !mine.screen || window.screen === mine.screen;
    }

    function trayDropAt(window: var, x: real, y: real): bool {
        if (!root.onDragScreen(window) || TrayDrag.kind === "icon" || TrayDrag.claimedByAnother(root, x, y))
            return false;
        const p = root.barPoint(x, y);
        return p.x >= -2 && p.y >= -2 && p.x <= root.width + 2 && p.y <= root.height + 2;
    }


    function trayDrop(source: var, x: real, y: real): void {
        if (!source)
            return;
        if (source.kind === "icon")
            return;

        const zone = root.zoneAt(x, y);
        const slot = zone ? zone.slotAt(x, y) : null;
        const id = source.kind === "icon" ? TrayRegistry.rowOf(source.key) : source.widgetId;
        const beforeId = slot?.id ?? "";
        BarPlacements.setPlacement(id, "bar", {
            zone: zone ? zone.zone : "right",
            beforeId: beforeId,
            beforeKey: beforeId ? TrayRegistry.keyOfRow(beforeId) : "",
            inStatusPill: false
        });
    }

    function resetHover(): void {
        if (currentHoveredItem)
            currentHoveredItem = null;
    }

    function getLoaderAt(x, y) {
        root.hoveredTray = null;

        for (const zone of root.zones) {
            const localPos = mapToItem(zone, x, y);
            if (localPos.x < 0 || localPos.x > zone.width || localPos.y < 0 || localPos.y > zone.height)
                continue;
            const ch = zone.childAt(localPos.x, localPos.y);
            if (!ch || !ch.hasOwnProperty("id"))
                continue;
            if ((ch.id === "tray" || ch.id === "statusIcons") && ch.item && typeof ch.item.widgetAt === "function") {
                const inner = ch.item.widgetAt(root, x, y);
                if (inner) {
                    if (ch.id === "tray")
                        root.hoveredTray = ch;
                    return inner;
                }
            }
            if (ch.id === "tray")
                root.hoveredTray = ch;
            return ch;
        }
        return null;
    }

    function closeTray(): void {
        if (popouts.currentName !== "trayOverflow")
            return;
        if (popouts.staysOpen)
            return;
        popouts.hasCurrent = false;
    }

    function isInfoOnlyOnHover(id: string): bool {
        switch (id) {
        case "appmenu":
        case "github":
        case "keepawake":
        case "media":
        case "performance":
        case "shortcuts":
        case "screencapture":
        case "updateIndicator":
        case "weather":
            return true;
        default:
            return BarWidgets.statusIconId(id).length > 0;
        }
    }

    function checkPopout(pos: real): void {
        if (popouts.hoverSuppressed)
            return;

        // A context menu stays open while the pointer moves over the bar, so
        // the hover routing below must not take it over or close it.
        if (popouts.isContextPopout)
            return;

        // A box the user opened is theirs to dismiss: hovering the bar must not swap
        // it for another panel or take it away.
        if (popouts.staysOpen && popouts.hasCurrent)
            return;

        // Dragging a widget between the tray and its overflow panel must not let
        // the hover routing swap the panel out from under the pointer.
        if (TrayDrag.active)
            return;

        const ch = getLoaderAt(isHorizontal ? pos : width / 2, isHorizontal ? height / 2 : pos);

        currentHoveredItem = ch?.item ?? null;

        if (root.hoveredTray) {
            closeTrayTimer.stop();
        } else if (!popouts.hasCurrent || !TrayRegistry.isTrayPopout(popouts.currentName)) {
            if (!closeTrayTimer.running)
                closeTrayTimer.restart();
        }

        if (!ch) {
            if (popouts.hasCurrent && (popouts.currentName === "dockhover" || popouts.currentName === "greeter" || popouts.currentName === "greetercontext")) return;
            if (!Config.bar.popouts.tray && TrayRegistry.isTrayPopout(popouts.currentName)) return;
            popouts.hasCurrent = false;
            return;
        }

        const id = ch.id;
        let mappedChPos = mapFromItem(ch, 0, 0);
        const top = isHorizontal ? mappedChPos.x : mappedChPos.y;

        if (id === "tray" && !Config.bar.popouts.tray) {
            return;
        } else if (id === "tray" && Config.bar.popouts.tray && !visibilities.sidebar) {
            // The arrow opens the overflow panel, and the bar's hover routing must not
            // close that panel the moment the pointer reaches it. Reaching an icon
            // only names it: the menu behind one is the right button's job.
            if ((ch.item as Tray).arrowHit(root, pos) && popouts.currentName !== "trayOverflow")
                popouts.hasCurrent = false;
        } else if (root.isInfoOnlyOnHover(id)) {
            return;
        } else if (id === "greeter") {
            if (Config.bar.popouts.greeter && Config.bar.greeter.showOnHover) {
                const item = ch.item as Item;
                if (item) {
                    const relPos = pos - top;
                    const inside = isHorizontal ? (relPos >= 0 && relPos <= item.implicitWidth) : (relPos >= 0 && relPos <= item.implicitHeight);
                    if (inside) {
                        if (!popouts.hasCurrent || popouts.currentName !== "greetercontext") {
                            popouts.currentName = "greeter";
                            popouts.currentCenter = isHorizontal ? item.mapToItem(null, item.implicitWidth / 2, 0).x : (item.mapToItem(null, 0, item.implicitHeight / 2).y ?? 0);
                            popouts.hasCurrent = true;
                        }
                    } else {
                        if (popouts.currentName !== "greetercontext") {
                            popouts.hasCurrent = false;
                        }
                    }
                } else {
                    popouts.hasCurrent = false;
                }
            } else {
                if (popouts.hasCurrent && popouts.currentName !== "greeter" && popouts.currentName !== "greetercontext")
                    popouts.hasCurrent = false;
            }
        } else if (id === "dock") {
            if (popouts.hasCurrent && (popouts.currentName === "dockcontext" || popouts.currentName === "dockbgcontext" || popouts.currentName === "greeter" || popouts.currentName === "greetercontext" || popouts.currentName === "statusiconscontext")) return;

            const item = ch.item;
            if (item && typeof item.handleHover === "function") {
                const relPos = pos - top;
                item.handleHover(relPos, isHorizontal, popouts);
                return;
            }
            popouts.hasCurrent = false;
        } else if (id === "github") {
            const item = ch.item as Item;
            if (item) {
                const relPos = pos - top;
                const inside = isHorizontal ? (relPos >= 0 && relPos <= item.implicitWidth) : (relPos >= 0 && relPos <= item.implicitHeight);
                if (inside) {
                    popouts.currentName = "github";
                    popouts.currentCenter = isHorizontal ? item.mapToItem(null, item.implicitWidth / 2, 0).x : (item.mapToItem(null, 0, item.implicitHeight / 2).y ?? 0);
                    popouts.hasCurrent = true;
                } else {
                    popouts.hasCurrent = false;
                }
            } else {
                popouts.hasCurrent = false;
            }
        } else if (id === "weather") {
            const item = ch.item as Item;
            if (item) {
                const relPos = pos - top;
                const inside = isHorizontal ? (relPos >= 0 && relPos <= item.implicitWidth) : (relPos >= 0 && relPos <= item.implicitHeight);
                if (inside) {
                    popouts.currentName = id;
                    popouts.currentCenter = isHorizontal ? item.mapToItem(null, item.implicitWidth / 2, 0).x : (item.mapToItem(null, 0, item.implicitHeight / 2).y ?? 0);
                    popouts.hasCurrent = true;
                } else {
                    popouts.hasCurrent = false;
                }
            } else {
                popouts.hasCurrent = false;
            }
        } else if (id === "media") {
            const item = ch.item as Item;
            if (item) {
                const relPos = pos - top;
                const inside = isHorizontal ? (relPos >= 0 && relPos <= item.implicitWidth) : (relPos >= 0 && relPos <= item.implicitHeight);
                if (inside) {
                    popouts.currentName = "media";
                    popouts.currentCenter = isHorizontal ? item.mapToItem(null, item.implicitWidth / 2, 0).x : (item.mapToItem(null, 0, item.implicitHeight / 2).y ?? 0);
                    popouts.hasCurrent = true;
                } else {
                    popouts.hasCurrent = false;
                }
            } else {
                popouts.hasCurrent = false;
            }
        } else if (id === "clock") {
            if (popouts.hasCurrent && popouts.currentName !== "clock")
                popouts.hasCurrent = false;
        } else {
            const item = ch.item;
            if (item && typeof item.handleHover === "function") {
                item.handleHover(pos - top, isHorizontal, popouts);
                return;
            }
            popouts.hasCurrent = false;
        }
    }

    function handleWheel(pos: real, angleDelta: point): void {
        const ch = getLoaderAt(isHorizontal ? pos : width / 2, isHorizontal ? height / 2 : pos);

        if (ch?.id === "dock") {
            if (ch.item && typeof ch.item.handleWheel === "function") {
                ch.item.handleWheel(angleDelta);
            }
            return;
        }

        const item = ch?.item;
        if (item && typeof item.handleWheel === "function") {
            const mappedChPos = mapFromItem(ch, 0, 0);
            item.handleWheel(pos - (isHorizontal ? mappedChPos.x : mappedChPos.y), isHorizontal, angleDelta);
            return;
        }

        const volumeHalf = BarScroll.isVolumeHalf(pos, isHorizontal ? screen.width : screen.height,
            Config.bar.scrollActions.invertSides);

        if (ch?.id === "workspaces" && Config.bar.scrollActions.workspaces) {
            const mon = (Config.bar.workspaces.perMonitor ? Kwin.monitorFor(screen) : Kwin.focusedMonitor);
            const specialWs = mon?.lastIpcObject.specialWorkspace.name;
            if (specialWs?.length > 0)
                Kwin.dispatch(Kwin.usingLua ? `hl.dsp.workspace.toggle_special("${specialWs.slice(8)}")` : `togglespecialworkspace ${specialWs.slice(8)}`);
            else {
                const activeId = Kwin.activeWsId;
                if (angleDelta.y < 0 || activeId > 1)
                    Kwin.dispatch(Kwin.usingLua ? `hl.dsp.focus({ workspace = "r${angleDelta.y > 0 ? "-" : "+"}1" })` : `workspace r${angleDelta.y > 0 ? "-" : "+"}1`);
            }
        } else if (volumeHalf && Config.bar.scrollActions.volume) {
            if (angleDelta.y > 0)
                Audio.incrementVolume();
            else if (angleDelta.y < 0)
                Audio.decrementVolume();
        } else if (Config.bar.scrollActions.brightness) {
            const monitor = Brightness.getMonitorForScreen(screen);
            if (angleDelta.y > 0)
                monitor.stepBrightness(GlobalConfig.services.brightnessIncrement);
            else if (angleDelta.y < 0)
                monitor.stepBrightness(-GlobalConfig.services.brightnessIncrement);
        }
    }

    function applyWidgetContext(widget: var): void {
        if (!widget)
            return;

        const context = {
            bar: root,
            screen: root.screen,
            popouts: root.popouts,
            visibilities: root.visibilities
        };

        for (const name in context)
            if (widget.hasOwnProperty(name))
                widget[name] = context[name];
    }

    Component.onCompleted: {
        Logger.mark("bar-ready");
        TrayDrag.register(root);
    }

    Component.onDestruction: TrayDrag.unregister(root)

    Timer {
        id: closeTrayTimer

        interval: 400
        onTriggered: root.closeTray()
    }

    BarZone {
        id: leftZone

        zone: "left"
        bar: root

        anchors.left: root.isHorizontal ? parent.left : undefined
        anchors.top: !root.isHorizontal ? parent.top : undefined
        anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
        anchors.horizontalCenter: !root.isHorizontal ? parent.horizontalCenter : undefined

        anchors.leftMargin: root.isHorizontal ? root.vPadding : 0
        anchors.topMargin: !root.isHorizontal ? root.vPadding : 0
    }

    BarZone {
        id: middleZone

        readonly property real idealX: (parent.width - width) / 2
        readonly property real minX: leftZone.x + leftZone.width + Tokens.spacing.medium
        readonly property real maxX: rightZone.x - width - Tokens.spacing.medium
        readonly property real idealY: (parent.height - height) / 2
        readonly property real minY: leftZone.y + leftZone.height + Tokens.spacing.medium
        readonly property real maxY: rightZone.y - height - Tokens.spacing.medium

        zone: "middle"
        bar: root

        anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
        anchors.horizontalCenter: !root.isHorizontal ? parent.horizontalCenter : undefined

        Binding on x {
            when: root.isHorizontal
            value: Math.max(middleZone.minX, Math.min(middleZone.idealX, middleZone.maxX))
        }

        Binding on y {
            when: !root.isHorizontal
            value: Math.max(middleZone.minY, Math.min(middleZone.idealY, middleZone.maxY))
        }
    }

    BarZone {
        id: rightZone

        zone: "right"
        bar: root

        anchors.right: root.isHorizontal ? parent.right : undefined
        anchors.bottom: !root.isHorizontal ? parent.bottom : undefined
        anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
        anchors.horizontalCenter: !root.isHorizontal ? parent.horizontalCenter : undefined

        anchors.rightMargin: root.isHorizontal ? root.vPadding + showDesktop.implicitWidth : 0
        anchors.bottomMargin: !root.isHorizontal ? root.vPadding + showDesktop.implicitHeight : 0
    }

    ShowDesktop {
        id: showDesktop

        isHorizontal: root.isHorizontal
        thickness: root.thickness

        anchors.right: root.isHorizontal ? parent.right : undefined
        anchors.bottom: !root.isHorizontal ? parent.bottom : undefined
        anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
        anchors.horizontalCenter: !root.isHorizontal ? parent.horizontalCenter : undefined
    }

    StyledRect {
        id: dropMarker

        readonly property point lead: {
            if (!root.dropZone)
                return Qt.point(0, 0);
            if (root.dropSlot) {
                const at = root.dropSlot.mapToItem(root, 0, 0);
                return root.isHorizontal ? Qt.point(at.x - root.iconSpacing / 2, at.y) : Qt.point(at.x, at.y - root.iconSpacing / 2);
            }
            return root.dropZone.mapToItem(root, root.dropZone.width, root.dropZone.height);
        }

        visible: root.dropActive
        width: root.isHorizontal ? Tokens.padding.extraSmall : Math.round(root.thickness * 0.6)
        height: root.isHorizontal ? Math.round(root.thickness * 0.6) : Tokens.padding.extraSmall
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        color: Colours.palette.m3primary
        x: Math.round(root.isHorizontal ? dropMarker.lead.x - dropMarker.width / 2 : (root.width - dropMarker.width) / 2)
        y: Math.round(root.isHorizontal ? (root.height - dropMarker.height) / 2 : dropMarker.lead.y - dropMarker.height / 2)
    }
}
