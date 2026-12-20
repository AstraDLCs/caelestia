pragma Singleton

import QtQuick

QtObject {
    id: root

    property var keys: []
    property string group: ""
    property string anchor: ""
    property point hotSpot
    property string screen: ""

    readonly property bool active: keys.length > 0

    function start(keys: var, group: string, anchor: string, hotSpot: point, screen: string): void {
        root.keys = keys;
        root.group = group;
        root.anchor = anchor;
        root.hotSpot = hotSpot;
        root.screen = screen;
    }

    function finish(): void {
        keys = [];
        group = "";
        anchor = "";
        screen = "";
    }
}
