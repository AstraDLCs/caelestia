pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// It owns the mode instead of the layout store, because nothing here is saved —
// the layout file only records where the widgets ended up.
Singleton {
    id: root

    property bool active: false

    property var clipboard: []

    function setActive(on: bool): void {
        if (active === on)
            return;
        if (on)
            ContextMenuStore.editMode = false;
        active = on;
    }

    function toggle(): void {
        setActive(!active);
    }

    function close(): void {
        setActive(false);
    }

    IpcHandler {
        function editWidgets(): void {
            root.setActive(true);
        }

        function exitWidgetEdit(): void {
            root.close();
        }

        function toggleWidgetEdit(): void {
            root.toggle();
        }

        target: "desktop"
    }
}
