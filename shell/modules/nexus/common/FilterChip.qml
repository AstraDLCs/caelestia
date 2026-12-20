pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    property string label: ""
    property bool selected: false

    signal clicked

    implicitWidth: content.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: content.implicitHeight + Tokens.padding.extraSmall * 2
    width: implicitWidth
    height: implicitHeight
    radius: Tokens.rounding.small
    color: root.selected ? Colours.palette.m3secondaryContainer : "transparent"
    border.width: 1
    border.color: root.selected ? "transparent" : Colours.palette.m3outlineVariant

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.label
    Accessible.checkable: true
    Accessible.checked: root.selected

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.clicked();
            event.accepted = true;
        }
    }

    StateLayer {
        anchors.fill: parent
        onClicked: root.clicked()
    }

    RowLayout {
        id: content

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            visible: root.selected
            text: "check"
            fontStyle: Tokens.font.icon.small
            color: Colours.palette.m3onSecondaryContainer
        }

        StyledText {
            text: root.label
            font: Tokens.font.label.medium
            color: root.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
        }
    }
}
