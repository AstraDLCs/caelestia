pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import "items"
import "services"

ListView {
    id: root

    required property real availableWidth

    readonly property int columns: 1
    readonly property real previewWidth: Math.min(availableWidth,
        Tokens.sizes.launcher.windowSwitcherWidth * Math.max(50, Math.min(150, GlobalConfig.tabSwitch.previewScale)) / 100)
    readonly property int itemWidth: Math.min(availableWidth, previewWidth + Tokens.padding.largeIncreased * 2)
    readonly property int itemsOnScreen: Math.max(1, Math.floor(availableWidth / Math.max(1, itemWidth)))

    function incrementCurrentIndex(): void { Windows.cycle(1); }
    function decrementCurrentIndex(): void { Windows.cycle(-1); }

    implicitWidth: Math.min(itemsOnScreen, count) * itemWidth
    implicitHeight: previewWidth / 16 * 9 + Tokens.padding.large * 3

    clip: true
    orientation: ListView.Horizontal
    snapMode: ListView.SnapToItem
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationEnabled: false
    preferredHighlightBegin: Math.max(0, (width - itemWidth) / 2)
    preferredHighlightEnd: Math.max(0, (width + itemWidth) / 2)
    highlightRangeMode: ListView.ApplyRange
    highlightMoveDuration: Tokens.anim.durations.expressiveFastSpatial
    currentIndex: Windows.selectedIndex

    model: ScriptModel {
        objectProp: "key"
        values: Windows.rows
    }

    delegate: WindowSwitcherItem {
        list: root
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            const delta = wheel.angleDelta.x || wheel.angleDelta.y || wheel.pixelDelta.x || wheel.pixelDelta.y;
            if (delta !== 0) {
                Windows.cycle(delta < 0 ? 1 : -1);
                wheel.accepted = true;
            }
        }
    }
}
