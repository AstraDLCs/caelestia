pragma Singleton

import QtQuick
import Quickshell

// Qt's own drag and drop is no use here: the gesture starts on the bar, which is
// a layer surface whose input region covers only its panels, so the pointer leaves
// the surface the drop would be delivered on. Tracking the pointer and resolving
// the release against the surfaces that accept it keeps the whole gesture inside
// one window.
Singleton {
    id: root

    property bool active: false
    property string kind: ""
    property string key: ""
    property string widgetId: ""
    property point pos: Qt.point(0, 0)
    property var window: null

    // A snapshot of the item the drag lifted, kept alive here because the grab
    // result owns the image its url points at. The gesture draws this under the
    // pointer so what is being carried is never a guess.
    property var ghost: null
    property real ghostWidth: 0
    property real ghostHeight: 0
    property point ghostOffset: Qt.point(0, 0)

    readonly property var targets: []

    function begin(kind: string, key: string, widgetId: string, window: var): void {
        root.kind = kind;
        root.key = key;
        root.widgetId = widgetId;
        root.window = window;
        root.ghost = null;
        root.active = true;
    }

    function setGhost(result: var, width: real, height: real, offset: point): void {
        if (!result)
            return;
        root.ghostWidth = width;
        root.ghostHeight = height;
        root.ghostOffset = offset;
        root.ghost = result;
    }

    function move(position: point): void {
        if (root.active)
            root.pos = position;
    }

    function toScreen(window: var, x: real, y: real): point {
        if (!window)
            return Qt.point(x, y);
        return Qt.point(window.x + x, window.y + y);
    }

    function toLocal(window: var, x: real, y: real): point {
        if (!window)
            return Qt.point(x, y);
        return Qt.point(x - window.x, y - window.y);
    }

    function finish(): void {
        if (!root.active)
            return;
        const target = root.targetAt(root.pos.x, root.pos.y);
        if (target)
            target.trayDrop(root.carried(), root.pos.x, root.pos.y);
        root.cancel();
    }

    function carried(): var {
        return {
            kind: root.kind,
            key: root.key,
            widgetId: root.widgetId
        };
    }

    function targetAt(x: real, y: real): var {
        for (let i = root.targets.length - 1; i >= 0; i--) {
            const target = root.targets[i];
            if (target && target.trayDropAt(root.window, x, y))
                return target;
        }
        return null;
    }

    function claimedByAnother(self: var, x: real, y: real): bool {
        for (let i = root.targets.length - 1; i >= 0; i--) {
            const target = root.targets[i];
            if (!target || target === self)
                continue;
            if (target.trayDropAt(root.window, x, y))
                return true;
        }
        return false;
    }

    function cancel(): void {
        root.active = false;
        root.kind = "";
        root.key = "";
        root.widgetId = "";
        root.window = null;
    }

    function register(target: var): void {
        if (!root.targets.includes(target))
            root.targets.push(target);
    }

    function unregister(target: var): void {
        const index = root.targets.indexOf(target);
        if (index >= 0)
            root.targets.splice(index, 1);
    }
}
