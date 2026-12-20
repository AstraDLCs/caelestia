pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.modules.bar
import "rows.js" as Rows

Item {
    id: root

    required property var bar
    required property string zone

    readonly property bool isHorizontal: root.bar.isHorizontal
    readonly property var entries: BarWidgets.normalizedZoneEntries({ entries: Config.bar.entries }, root.zone)

    property bool syncing: false
    property bool waiting: false

    property var watchers: []
    property bool placedOnce: false

    function rowIds(): var {
        const ids = [];
        for (let i = 0; i < rowModel.count; i++)
            ids.push(rowModel.get(i).id);
        return ids;
    }

    function sync(): void {
        if (root.syncing) {
            root.waiting = true;
            return;
        }
        root.syncing = true;
        try {
            for (const op of Rows.plan(root.rowIds(), root.entries ?? [])) {
                if (op.op === "insert")
                    rowModel.insert(op.index, op.entry);
                else if (op.op === "remove")
                    rowModel.remove(op.index);
                else
                    rowModel.set(op.index, op.entry);
            }
        } finally {
            root.syncing = false;
        }
        if (root.waiting) {
            root.waiting = false;
            root.sync();
        }
        root.place();
    }

    function place(): void {
        const rows = [];
        for (let i = 0; i < repeater.count; i++) {
            const item = repeater.itemAt(i);
            if (!item)
                continue;
            rows.push({
                item: item,
                id: item.widgetId,
                visible: item.visible,
                length: root.isHorizontal ? item.implicitWidth : item.implicitHeight,
                breadth: root.isHorizontal ? item.implicitHeight : item.implicitWidth
            });
        }

        const placed = Rows.place(rows, (root.entries ?? []).map(entry => entry.id), root.bar.iconSpacing);
        root.implicitWidth = root.isHorizontal ? placed.length : placed.breadth;
        root.implicitHeight = root.isHorizontal ? placed.breadth : placed.length;

        for (const slot of placed.places) {
            const item = rows[slot.index].item;
            if (root.isHorizontal) {
                item.x = slot.along;
                item.y = slot.cross;
            } else {
                item.x = slot.cross;
                item.y = slot.along;
            }
            item.barZonePlaced = true;
        }
        root.placedOnce = true;
    }

    function watch(item: var): void {
        if (!item)
            return;
        const watcher = rowWatcher.createObject(root, { row: item });
        if (watcher)
            root.watchers.push(watcher);
    }

    function unwatch(item: var): void {
        for (let i = root.watchers.length - 1; i >= 0; i--) {
            if (root.watchers[i].row !== item)
                continue;
            root.watchers[i].destroy();
            root.watchers.splice(i, 1);
        }
    }

    function slotAt(x: real, y: real): var {
        const p = root.pointIn(x, y);
        const along = root.isHorizontal ? p.x : p.y;
        const carried = root.bar.draggedRow();
        let best = null;
        let bestStart = Infinity;
        for (let i = 0; i < repeater.count; i++) {
            const item = repeater.itemAt(i);
            if (!item || !item.visible || item.id === carried)
                continue;
            const start = root.isHorizontal ? item.x : item.y;
            const size = root.isHorizontal ? item.implicitWidth : item.implicitHeight;
            // A row with no length of its own holds no place, so a drop cannot go in front
            // of it: the line would sit in a gap that is not there.
            if (size <= 0)
                continue;
            if (along > start + size || start >= bestStart)
                continue;
            best = item;
            bestStart = start;
        }
        return best;
    }

    // A drop arrives in the scene's coordinates, because the box it may come from is a
    // different window: the bar turns that into one of its own, and this map takes it the
    // rest of the way in.
    function pointIn(x: real, y: real): point {
        const own = root.bar.barPoint(x, y);
        return root.mapFromItem(root.bar, own.x, own.y);
    }

    onEntriesChanged: root.sync()

    Component.onCompleted: root.sync()

    ListModel {
        id: rowModel
    }

    Component {
        id: rowWatcher

        Connections {
            required property var row

            function onImplicitWidthChanged(): void {
                root.place();
            }

            function onImplicitHeightChanged(): void {
                root.place();
            }

            function onVisibleChanged(): void {
                root.place();
            }

            target: row
        }
    }

    BarWidgetDelegate {
        id: rowDelegate

        bar: root.bar
    }

    Repeater {
        id: repeater

        model: rowModel
        delegate: rowDelegate

        onItemAdded: (index, item) => {
            root.watch(item);
            root.place();
        }
        onItemRemoved: (index, item) => {
            root.unwatch(item);
            root.place();
        }
    }

    Behavior on implicitWidth {
        enabled: root.placedOnce && root.visible

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    Behavior on implicitHeight {
        enabled: root.placedOnce && root.visible

        Anim {
            type: Anim.DefaultSpatial
        }
    }
}
