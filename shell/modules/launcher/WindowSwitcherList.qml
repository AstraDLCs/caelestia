pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import "items"
import "services"

ListView {
    id: root

    required property real availableWidth
    required property real availableHeight

    readonly property int columns: 1
    readonly property real captionHeight: GlobalConfig.tabSwitch.titleVisibility === "never" ? 0
        : Math.ceil(titleMetrics.height) + Tokens.spacing.small / 2
    readonly property real verticalInset: Tokens.padding.large + Tokens.padding.medium
    readonly property real previewWidth: Math.max(1, Math.min(availableWidth - Tokens.padding.largeIncreased * 2,
        (availableHeight - verticalInset - captionHeight) * 16 / 9,
        Tokens.sizes.launcher.windowSwitcherWidth * Math.max(50, Math.min(150, GlobalConfig.tabSwitch.previewScale)) / 100))
    readonly property real previewHeight: previewWidth * 9 / 16
    readonly property int itemWidth: Math.min(availableWidth, previewWidth + Tokens.padding.largeIncreased * 2)
    readonly property int itemsOnScreen: Math.max(1, Math.floor(availableWidth / Math.max(1, itemWidth)))

    function incrementCurrentIndex(): void { Windows.cycle(1); }
    function decrementCurrentIndex(): void { Windows.cycle(-1); }

    implicitWidth: Math.min(itemsOnScreen, count) * itemWidth
    implicitHeight: Math.ceil(previewHeight + verticalInset + captionHeight)

    clip: true
    orientation: ListView.Horizontal
    snapMode: ListView.SnapToItem
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationEnabled: false
    preferredHighlightBegin: Math.max(0, (width - itemWidth) / 2)
    preferredHighlightEnd: Math.max(0, (width + itemWidth) / 2)
    highlightRangeMode: count > itemsOnScreen ? ListView.StrictlyEnforceRange : ListView.NoHighlightRange
    highlightMoveDuration: Tokens.anim.durations.expressiveFastSpatial

    // A drag changes the highlighted card directly, without a shortcut.
    onCurrentIndexChanged: {
        if (moving && currentItem?.modelData)
            Windows.select(currentItem.modelData.key);
    }

    model: ScriptModel {
        objectProp: "key"
        values: Windows.rows
    }

    delegate: WindowSwitcherItem {
        list: root
    }

    FontMetrics {
        id: titleMetrics

        font: root.Tokens.font.body.medium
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
