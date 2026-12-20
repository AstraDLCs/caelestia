pragma ComponentBehavior: Bound

import QtQuick
import qs.services

// Lifting something off the bar: a tray icon, a bar widget or a status icon. The
// gesture is recognised over the item rather than by watching its press, so
// whatever sits under the pointer still gets its click.
DragHandler {
    id: root

    property string kind: "widget"
    property string key: ""
    property string widgetId: ""
    property Item ghostSource: root.item

    readonly property Item item: parent
    property bool ownsDrag: false

    signal dropped()

    function screenPoint(scene: point): point {
        return TrayDrag.toScreen(root.item ? root.item.Window.window : null, scene.x, scene.y);
    }

    target: null
    grabPermissions: PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything

    onActiveChanged: {
        if (!root.item)
            return;

        if (active) {
            if (TrayDrag.active)
                TrayDrag.cancel();

            root.ownsDrag = true;
            TrayDrag.begin(root.kind, root.key, root.widgetId, root.item.Window.window);
            TrayDrag.move(root.screenPoint(centroid.scenePosition));
            const source = root.ghostSource ?? root.item;
            const grabbedAt = source.mapFromItem(root.item, centroid.pressPosition.x, centroid.pressPosition.y);
            source.grabToImage(result => TrayDrag.setGhost(result, source.width, source.height, grabbedAt));
        } else if (root.ownsDrag) {
            root.ownsDrag = false;
            TrayDrag.finish();
            root.dropped();
        }
    }

    Component.onDestruction: {
        if (root.ownsDrag) {
            root.ownsDrag = false;
            TrayDrag.cancel();
        }
    }

    onTranslationChanged: {
        if (active)
            TrayDrag.move(root.screenPoint(centroid.scenePosition));
    }
}
