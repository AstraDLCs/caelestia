pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar
import qs.modules.bar.components as BarComponents
import "../../../services/trayplacement.js" as Placement
import "../components/rows.js" as Rows

Item {
    id: root

    required property var popouts
    property real scaleOffset: 1.0
    property real fontScale: 1.0
    property bool ready: false
    property bool _isSidebarOpen: false
    readonly property real radius: Tokens.rounding.large * root.scaleOffset

    readonly property var items: TrayRegistry.overflowItems
    property Item hoveredItem: null
    property string hoveredLabel: ""
    readonly property var widgets: BarWidgets.overflowWidgets(GlobalConfig.bar)

    readonly property var cells: {
        const list = [];
        for (const item of root.items) {
            const key = TrayRegistry.keyOfItem(item);
            list.push({
                kind: "trayItem",
                item: item,
                key: key,
                id: TrayRegistry.rowOf(key)
            });
        }
        for (const widget of root.widgets)
            list.push({
                kind: "widget",
                item: widget,
                key: "",
                id: widget.id
            });
        // Tray apps are ordered by the tray's own order; only the bar widgets keep the
        // bar's entry order, so a drop inside the box and the tray agree on the place.
        const entryIds = (GlobalConfig.bar.entries ?? []).map(entry => entry.id).filter(id => TrayRegistry.keyOfRow(id).length === 0);
        return Rows.ordered(list, entryIds, cell => cell.id);
    }

    readonly property int maxColumns: Math.max(3, Math.min(10, Config.bar.tray.columns))
    readonly property int minColumns: 1
    readonly property int minRows: 1
    readonly property int filled: root.items.length + root.widgets.length
    readonly property int columns: Math.max(root.minColumns, Math.min(root.maxColumns, root.filled))
    readonly property int rows: Math.max(root.minRows, Math.ceil(root.filled / root.columns))

    readonly property real buttonSize: Math.max(22, BarWidgets.barThickness - Tokens.padding.extraSmall * 2)
    readonly property real cell: Math.max(44 * root.scaleOffset * root.fontScale, root.buttonSize + Tokens.padding.extraSmall * 2)
    readonly property real gap: Tokens.spacing.small * root.scaleOffset
    readonly property real innerPadding: Tokens.padding.medium * root.scaleOffset / 2
    readonly property real gridWidth: root.columns * root.cell + (root.columns - 1) * root.gap + root.innerPadding * 2
    readonly property real gridHeight: root.rows * root.cell + (root.rows - 1) * root.gap + root.innerPadding * 2
    readonly property bool targeted: TrayDrag.active && root.trayDropAt(TrayDrag.window, TrayDrag.pos.x, TrayDrag.pos.y)

    function onDragScreen(window: var): bool {
        const mine = root.Window.window;
        if (!window || !mine)
            return false;
        return !window.screen || !mine.screen || window.screen === mine.screen;
    }

    function trayDropAt(window: var, x: real, y: real): bool {
        if (!root.visible || !root.onDragScreen(window))
            return false;
        const own = TrayDrag.toLocal(root.Window.window, x, y);
        const p = root.mapFromItem(null, own.x, own.y);
        return p.x >= 0 && p.y >= 0 && p.x <= root.width && p.y <= root.height;
    }

    function entryAt(x: real, y: real): var {
        const cell = root.dropCell(x, y);
        if (!cell)
            return null;
        return cell.key.length > 0 ? {
            key: cell.key
        } : {
            id: cell.id
        };
    }

    // The cell the drop goes in front of, or nothing for the end of the box: the slot the
    // carried icon would take, counted over the grid as it is drawn. Emptiness is not the
    // same as "nothing to write" — the caller writes the end of the box for it.
    function dropCell(x: real, y: real): var {
        const own = TrayDrag.toLocal(root.Window.window, x, y);
        const cells = [];
        for (let i = 0; i < grid.children.length; i++) {
            const child = grid.children[i];
            if (!child || child.width <= 0 || !child.visible)
                continue;

            const key = child.trayKey ?? "";
            const id = child.widgetId ?? child.id ?? "";
            if (key.length === 0 && (typeof id !== "string" || id.length === 0))
                continue;
            cells.push({
                child: child,
                key: key,
                id: id,
                origin: child.mapToItem(null, 0, 0)
            });
        }
        if (cells.length === 0)
            return undefined;

        const carried = cell => cell.key.length > 0 ? cell.key === TrayDrag.key : cell.id === TrayDrag.widgetId;

        let best = 0;
        let bestDist = Infinity;
        for (let i = 0; i < cells.length; i++) {
            const dx = own.x - (cells[i].origin.x + cells[i].child.width / 2);
            const dy = own.y - (cells[i].origin.y + cells[i].child.height / 2);
            const dist = dx * dx + dy * dy;
            if (dist < bestDist) {
                bestDist = dist;
                best = i;
            }
        }

        const nearest = cells[best];
        const pastMiddle = root.columns > 1 ? own.x > nearest.origin.x + nearest.child.width / 2 : own.y > nearest.origin.y + nearest.child.height / 2;
        const slot = pastMiddle ? best + 1 : best;
        const rest = cells.filter(cell => !carried(cell));
        return rest[Placement.dropIndex(slot, cells.findIndex(carried))];
    }

    function trayDrop(source: var, x: real, y: real): void {
        if (!source)
            return;

        const target = root.entryAt(x, y);
        const id = source.kind === "icon" ? TrayRegistry.rowFor(source.key) : source.widgetId;
        BarPlacements.setPlacement(id, BarPlacements.trayZone, {
            beforeId: target?.id ?? "",
            beforeKey: target?.key ?? ""
        });
    }

    function setHoveredIcon(icon: var, hovered: bool): void {
        if (hovered) {
            root.hoveredItem = icon;
            root.hoveredLabel = icon.tooltip;
        } else if (root.hoveredItem === icon) {
            root.hoveredItem = null;
            root.hoveredLabel = "";
        }
    }

    implicitWidth: root.gridWidth
    implicitHeight: root.gridHeight
    width: implicitWidth
    height: implicitHeight

    Component.onCompleted: {
        TrayDrag.register(root);
        Qt.callLater(() => root.ready = true);
    }

    Component.onDestruction: TrayDrag.unregister(root)

    Behavior on implicitWidth {
        enabled: root.ready

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on implicitHeight {
        enabled: root.ready

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    StyledRect {
        anchors.fill: parent
        z: -1
        radius: Tokens.rounding.large * root.scaleOffset
        color: "transparent"
        border.width: root.targeted ? 1.5 : 0
        border.color: Colours.palette.m3primary
        opacity: root.targeted ? 1 : 0

        Behavior on opacity {
            Anim {}
        }
    }

    Grid {
        id: grid

        anchors.centerIn: parent
        columns: root.columns
        spacing: root.gap
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
        scale: root.targeted ? 1.06 : 1

        // Cells take their places rather than appearing where they end up, so a box that
        // grows reads as snapping to the next column. Cells are added again whenever the
        // list is rebuilt, so adding does not animate: a moved icon would otherwise look
        // like every icon in the box vanishing and coming back.
        move: Transition {
            Anim {
                properties: "x,y"
                easing: Tokens.anim.standardDecel
            }
        }

        Behavior on scale {
            Anim {}
        }

        Repeater {
            model: ScriptModel {
                values: root.cells
            }

            delegate: Item {
                id: cell

                required property var modelData

                readonly property bool isTrayItem: cell.modelData.kind === "trayItem"
                readonly property bool isIcon: !cell.isTrayItem && cell.modelData.item.kind === "statusIcon"
                readonly property string trayKey: cell.isTrayItem ? cell.modelData.key : ""
                readonly property string widgetId: cell.isTrayItem ? "" : cell.modelData.id
                readonly property bool hovered: cellHover.hovered || (trayIcon.item ? trayIcon.item.hovered : false) || (icon.item ? icon.item.hovered : false)

                implicitWidth: root.cell
                implicitHeight: root.cell

                StyledRect {
                    anchors.centerIn: parent
                    width: root.buttonSize
                    height: root.buttonSize
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3onSurface
                    opacity: cell.hovered ? 0.12 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                HoverHandler {
                    id: cellHover
                }

                Loader {
                    id: trayIcon

                    anchors.centerIn: parent
                    width: root.buttonSize
                    height: root.buttonSize
                    active: cell.isTrayItem

                    sourceComponent: Component {
                        BarComponents.TrayItem {
                            implicitWidth: root.buttonSize
                            implicitHeight: root.buttonSize
                            modelData: cell.modelData.item
                            popouts: root.popouts
                            insidePopout: true
                            ownHover: false

                            onHoveredChanged: root.setHoveredIcon(this, hovered)
                        }
                    }
                }

                Loader {
                    id: icon

                    anchors.centerIn: parent
                    width: root.buttonSize
                    height: root.buttonSize
                    active: cell.isIcon

                    sourceComponent: Component {
                        BarComponents.StatusIcon {
                            implicitWidth: root.buttonSize
                            implicitHeight: root.buttonSize
                            entryId: cell.widgetId
                            popouts: root.popouts
                            draggable: true
                            insidePopout: true
                            ownHover: false

                            onHoveredChanged: root.setHoveredIcon(this, hovered)
                        }
                    }
                }

                Loader {
                    id: widget

                    anchors.centerIn: parent
                    active: !cell.isTrayItem && !cell.isIcon

                    sourceComponent: Component {
                        BarComponents.BarWidgetCell {
                            readonly property real fit: Math.min(1, root.cell / Math.max(1, implicitWidth, implicitHeight))

                            entry: cell.modelData.item
                            popouts: root.popouts
                            ownHover: false
                            scale: fit
                            smooth: true
                        }
                    }
                }
            }
        }

        // An empty box is just the room it keeps: a cell standing in for the icons that
        // will fill it reads as something to press, and there is nothing there to press.
    }

    // Where a drag would land: the same line the bar draws, in the gap before the cell the
    // icon would take, so it is clear which place it is going to. It reads the drop the
    // same way the drop itself does, so the line and the result cannot disagree.
    StyledRect {
        id: dropMarker

        readonly property var cell: root.targeted ? root.dropCell(TrayDrag.pos.x, TrayDrag.pos.y) : undefined
        readonly property bool across: root.columns > 1
        readonly property point lead: dropMarker.cell ? dropMarker.cell.child.mapToItem(root, 0, 0) : Qt.point(root.gridWidth - root.innerPadding / 2, root.gridHeight)

        visible: root.targeted
        width: dropMarker.across ? Tokens.padding.extraSmall : Math.round(root.cell * 0.6)
        height: dropMarker.across ? (dropMarker.cell ? Math.round(dropMarker.cell.child.height) : Math.round(root.gridHeight)) : Tokens.padding.extraSmall
        radius: Tokens.rounding.full
        color: Colours.palette.m3primary
        x: Math.round(dropMarker.across ? dropMarker.lead.x - root.gap / 2 - dropMarker.width / 2 : (root.width - dropMarker.width) / 2)
        y: Math.round(dropMarker.across ? dropMarker.lead.y : dropMarker.lead.y - root.gap / 2 - dropMarker.height / 2)
    }

    Item {
        id: nameOverlay

        readonly property point origin: root.hoveredItem ? root.hoveredItem.mapToItem(parent, 0, 0) : Qt.point(0, 0)

        parent: root.Window.window ? root.Window.contentItem : root
        z: 10000
        visible: root.hoveredLabel.length > 0 && root.hoveredItem !== null && root.visible
        implicitWidth: nameTag.implicitWidth
        implicitHeight: nameTag.implicitHeight
        width: implicitWidth
        height: implicitHeight

        x: root.hoveredItem ? Math.min(Math.max(Math.round(origin.x + (root.hoveredItem.width - width) / 2), 0), Math.max(0, parent.width - width)) : 0
        y: {
            if (!root.hoveredItem)
                return 0;
            const rootY = root.mapToItem(parent, 0, 0).y;
            const below = origin.y + root.hoveredItem.height + Tokens.spacing.extraSmall;
            const above = origin.y - height - Tokens.spacing.extraSmall;
            const wanted = above >= rootY + Tokens.padding.small ? above : below;
            return Math.min(Math.max(wanted, 0), Math.max(0, parent.height - height));
        }

        StyledRect {
            id: nameTag

            implicitWidth: nameText.implicitWidth + Tokens.padding.medium * 2
            implicitHeight: nameText.implicitHeight + Tokens.padding.small * 2
            width: implicitWidth
            height: implicitHeight
            radius: Tokens.rounding.medium
            color: Colours.palette.m3surfaceContainerHighest

            StyledText {
                id: nameText

                anchors.centerIn: parent
                text: root.hoveredLabel
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.small
            }
        }
    }
}
