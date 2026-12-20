import QtQuick
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    property bool first
    property bool last
    property bool isSelected: false
    property bool showDivider: false

    function attachToGroup(index: int, count: int): void {
        first = index === 0;
        last = index === count - 1;
        showDivider = index > 0;
    }

    color: isSelected ? Colours.layer(Colours.palette.m3surfaceContainerHigh, 4) : Colours.tPalette.m3surfaceContainer
    border.width: isSelected ? 2 : 0
    border.color: Colours.palette.m3primary
    topLeftRadius: isSelected ? Tokens.rounding.extraLargeIncreased : first ? Tokens.rounding.extraLarge : 0
    topRightRadius: isSelected ? Tokens.rounding.extraLargeIncreased : first ? Tokens.rounding.extraLarge : 0
    bottomLeftRadius: isSelected ? Tokens.rounding.extraLargeIncreased : last ? Tokens.rounding.extraLarge : 0
    bottomRightRadius: isSelected ? Tokens.rounding.extraLargeIncreased : last ? Tokens.rounding.extraLarge : 0

    onVisibleChanged: {
        const section = root.parent?.parent;
        if (section && section.visible && typeof section.syncRows === "function")
            Qt.callLater(section.syncRows);
    }

    StyledRect {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Tokens.padding.largeIncreased
        anchors.rightMargin: Tokens.padding.largeIncreased
        height: 1
        color: Colours.palette.m3outlineVariant
        opacity: 0.5
        visible: root.showDivider && !root.isSelected
    }

    Behavior on topLeftRadius {
        Anim {}
    }
    Behavior on topRightRadius {
        Anim {}
    }
    Behavior on bottomLeftRadius {
        Anim {}
    }
    Behavior on bottomRightRadius {
        Anim {}
    }

    Behavior on color {
        CAnim {}
    }
}
