pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.modules.launcher.services

HoverHandler {
    id: root

    required property string entryKey
    property point lastPosition: Qt.point(-1, -1)

    onHoveredChanged: {
        if (!hovered)
            lastPosition = Qt.point(-1, -1);
    }
    onPointChanged: {
        // A tile moving under a stationary cursor must not take over selection.
        const position = point.scenePosition;
        if (hovered && GlobalConfig.tabSwitch.hoverSelect && lastPosition.x >= 0
            && (position.x !== lastPosition.x || position.y !== lastPosition.y))
            Windows.select(entryKey);
        lastPosition = position;
    }
}
