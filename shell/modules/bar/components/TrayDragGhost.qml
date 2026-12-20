pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    property bool shown: false

    readonly property real side: Math.max(Math.min(TrayDrag.ghostWidth, TrayDrag.ghostHeight), Tokens.sizes.bar.innerWidth)

    width: root.side
    height: root.side

    visible: root.shown && TrayDrag.ghost !== null
    x: TrayDrag.pos.x - root.width / 2
    y: TrayDrag.pos.y - root.height / 2
    scale: TrayDrag.active ? 1.06 : 0.86
    opacity: TrayDrag.active ? 1 : 0

    Behavior on scale {
        Anim {}
    }

    Behavior on opacity {
        Anim {
            type: Anim.FastEffects
        }
    }

    Connections {
        function onActiveChanged(): void {
            if (TrayDrag.active) {
                root.shown = true;
            } else {
                releaseTimer.restart();
            }
        }

        target: TrayDrag
    }

    Timer {
        id: releaseTimer

        interval: Tokens.anim.durations.expressiveFastEffects
        onTriggered: root.shown = false
    }

    Item {
        id: viewport

        anchors.fill: parent
        clip: true

        Image {
            width: TrayDrag.ghostWidth
            height: TrayDrag.ghostHeight
            x: viewport.width / 2 - TrayDrag.ghostOffset.x
            y: viewport.height / 2 - TrayDrag.ghostOffset.y
            source: TrayDrag.ghost === null ? "" : TrayDrag.ghost.url
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
    }
}
