pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.components.misc
import qs.utils

Scope {
    id: root

    property bool windowActive: false
    property bool pendingOpen: false
    property var parsedState: null

    function open(): void {
        root.windowActive = true;
        if (windowLoader.item) {
            root.pendingOpen = false;
            windowLoader.item.reveal(false);
        } else {
            root.pendingOpen = true;
        }
    }

    function toggle(): void {
        if (root.windowActive && windowLoader.item)
            windowLoader.item.toggle();
        else
            root.open();
    }

    function checkUnread(textContent: string): void {
        let acknowledged = [];
        let showAfterUpdate = true;
        try {
            const data = JSON.parse(textContent);
            acknowledged = Array.isArray(data.acknowledged) ? data.acknowledged : [];
            showAfterUpdate = data.showAfterUpdate !== false;
        } catch (e) {
            console.warn("WhatsNewGate: ignoring unreadable state: " + e);
        }
        root.parsedState = { acknowledged: acknowledged, showAfterUpdate: showAfterUpdate };
        if (showAfterUpdate && entriesModel.list.some(entry => !acknowledged.includes(entry.revision)))
            root.windowActive = true;
    }

    Entries {
        id: entriesModel
    }

    FileView {
        id: stateFile

        printErrors: false
        path: `${Paths.state}/whatsnew.json`

        onLoaded: root.checkUnread(text())
        onLoadFailed: root.checkUnread("{}")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "whatsnew"
        description: qsTr("What's New")
        onPressed: root.toggle()
    }

    IpcHandler {
        function open(): void {
            root.open();
        }

        function toggle(): void {
            root.toggle();
        }

        target: "whatsnew"
    }

    Loader {
        id: windowLoader

        active: root.windowActive
        source: active ? Qt.resolvedUrl("WhatsNewWindow.qml") : ""

        onLoaded: {
            // A manually opened window is already shown before its state resolves, so
            // resolveState cannot dismiss it as "nothing unread" during initialization.
            if (root.pendingOpen) {
                root.pendingOpen = false;
                item.reveal(false);
            }
            if (root.parsedState)
                item.initialState = root.parsedState;
        }

        Connections {
            function onDismissed(): void {
                if (windowLoader.item) {
                    root.parsedState = {
                        acknowledged: windowLoader.item.acknowledged.slice(),
                        showAfterUpdate: windowLoader.item.showAfterUpdate
                    };
                }
                root.windowActive = false;
                Qt.callLater(() => CUtils.trimComponentCache());
            }

            target: windowLoader.item
        }
    }
}
