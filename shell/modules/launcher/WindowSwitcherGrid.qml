pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import "items"
import "services"

GridView {
    id: root

    required property int columns
    required property bool compact

    readonly property real gap: Tokens.spacing.medium

    function incrementCurrentIndex(): void { Windows.cycle(1); }
    function decrementCurrentIndex(): void { Windows.cycle(-1); }

    function revealSelection(): void {
        if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, GridView.Contain);
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationEnabled: false
    currentIndex: Windows.selectedIndex

    onCurrentIndexChanged: Qt.callLater(root.revealSelection)
    onColumnsChanged: Qt.callLater(root.revealSelection)
    onHeightChanged: Qt.callLater(root.revealSelection)
    onCellHeightChanged: Qt.callLater(root.revealSelection)

    model: ScriptModel {
        objectProp: "key"
        values: Windows.rows
    }

    delegate: WindowSwitcherTile {
        id: tile

        required property int index

        readonly property int rowStart: index - index % root.columns
        readonly property int rowCount: Math.min(root.columns, root.count - rowStart)

        width: Math.max(1, root.cellWidth - root.gap)
        height: Math.max(1, root.cellHeight - root.gap)
        selected: modelData.key === Windows.selectedKey
        compact: root.compact
        inView: y + height > root.contentY && y < root.contentY + root.height

        // GridView keeps its cell positions for scrolling and virtualization.
        // Translate the tile and its hit target together to center the visible row.
        transform: Translate {
            x: {
                const rowWidth = (tile.rowCount - 1) * root.cellWidth + tile.width;
                const indexInRow = tile.index - tile.rowStart;
                const column = root.effectiveLayoutDirection === Qt.RightToLeft
                    ? tile.rowCount - 1 - indexInRow : indexInRow;
                return (root.width - rowWidth) / 2 + column * root.cellWidth - tile.x;
            }
        }
    }
}
