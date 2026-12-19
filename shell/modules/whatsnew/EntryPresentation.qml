pragma ComponentBehavior: Bound

import QtQuick

QtObject {
    id: root

    property var entry: null
    property var info: null
    property bool unread: false
    property bool revealed: true
    property bool entranceAnimate: false
    property bool animationsEnabled: true
    property int delayIndex: 0
    property int distance: 16
    property int animationDuration: 150
    property var animationEasing
    property real entrance: 1
    property NumberAnimation entranceAnim: NumberAnimation {
        target: root
        property: "entrance"
        from: 0
        to: 1
        duration: root.animationDuration
        easing: root.animationEasing
    }
    property Timer revealTimer: Timer {
        interval: 0
        onTriggered: root.entranceAnim.restart()
    }

    readonly property bool animate: root.entranceAnimate && root.animationsEnabled
    readonly property string accessibleDescription: {
        const parts = [];
        if (root.info && root.info.label)
            parts.push(root.info.label);
        if (root.unread)
            parts.push(qsTr("Unread"));
        if (root.entry && root.entry.description)
            parts.push(root.entry.description);
        return parts.join(", ");
    }

    function sync(): void {
        root.entranceAnim.stop();
        root.revealTimer.stop();
        if (!root.revealed) {
            root.entrance = 0;
            return;
        }
        if (!root.animate) {
            root.entrance = 1;
            return;
        }
        root.entrance = 0;
        if (root.delayIndex > 0) {
            root.revealTimer.interval = Math.min(root.delayIndex, 8) * 25;
            root.revealTimer.restart();
        } else {
            root.entranceAnim.restart();
        }
    }

    onRevealedChanged: root.sync()
    onAnimateChanged: root.sync()
    Component.onCompleted: root.sync()
}
