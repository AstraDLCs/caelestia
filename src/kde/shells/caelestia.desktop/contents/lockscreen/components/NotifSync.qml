import QtQuick

Item {
    id: root

    property bool active: true
    property var items: []
    property bool quiet: false

    function refresh(): void {
        list.send("notifs list");
    }

    function clearAll(): void {
        root.items = [];
        clear.send("notifs clear");
    }

    function setGameQuiet(held: bool): void {
        hold.send("notifs setDndHold lockGame " + (held ? "true" : "false"));
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onRunningChanged: if (running) root.refresh()
        onTriggered: root.refresh()
    }

    ShellCall {
        id: list

        onReplied: output => {
            try {
                const snapshot = JSON.parse(output);
                if (!snapshot || !Array.isArray(snapshot.items))
                    return;

                root.items = snapshot.items;
                root.quiet = snapshot.quiet === true;
            } catch (e) {}
        }
    }

    ShellCall {
        id: clear

        onReplied: root.refresh()
    }

    ShellCall {
        id: hold

        onReplied: root.refresh()
    }
}
