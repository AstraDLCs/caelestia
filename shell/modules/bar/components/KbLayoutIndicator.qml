pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

StyledRect {
    id: root

    required property var popouts

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness

    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, Config.bar.widgetBackgroundOpacity)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full

    implicitWidth: isHorizontal ? (layoutLabel.implicitWidth + Tokens.padding.medium * 2) : barThickness
    implicitHeight: isHorizontal ? barThickness : (layoutLabel.implicitHeight + Tokens.padding.medium * 2)

    StyledText {
        id: layoutLabel

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium

        horizontalAlignment: Text.AlignHCenter
        text: Kwin.kbLayout.toUpperCase()
        color: Colours.palette.m3secondary
        font: Tokens.font.mono.medium
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            root.popouts.currentName = "elementscontext";
            root.popouts.currentCenter = root.isHorizontal ? root.mapToItem(null, root.implicitWidth / 2, 0).x : (root.mapToItem(null, 0, root.implicitHeight / 2).y ?? 0);
            root.popouts.hasCurrent = true;
            mouse.accepted = true;
        }
    }
}
