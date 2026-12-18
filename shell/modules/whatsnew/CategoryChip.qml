pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    property string label: ""
    property string icon: ""
    property int count: 0
    property bool selected: false
    readonly property string accessibleLabel: root.count > 0 ? qsTr("%1 (%2)").arg(root.label).arg(root.count) : root.label
    readonly property color foreground: root.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant

    signal activated()
    signal previousRequested()
    signal nextRequested()

    implicitWidth: row.implicitWidth + Tokens.padding.medium * 2
    implicitHeight: Math.max(40, row.implicitHeight + Tokens.padding.small * 2)
    radius: Tokens.rounding.full
    color: root.selected ? Colours.palette.m3secondaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
    border.width: root.activeFocus ? 2 : 1
    border.color: root.activeFocus ? Colours.palette.m3primary : root.selected ? "transparent" : Colours.palette.m3outlineVariant
    antialiasing: true

    activeFocusOnTab: true
    Accessible.role: Accessible.RadioButton
    Accessible.name: root.accessibleLabel
    Accessible.checkable: true
    Accessible.checked: root.selected
    Accessible.onPressAction: root.activated()

    Keys.onLeftPressed: event => {
        root.previousRequested();
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        root.nextRequested();
        event.accepted = true;
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            root.activated();
            event.accepted = true;
        }
    }

    StateLayer {
        anchors.fill: parent
        radius: root.radius
        color: root.foreground
        onClicked: {
            root.forceActiveFocus();
            root.activated();
        }
    }

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.small

        MaterialIcon {
            visible: root.icon !== ""
            text: root.icon
            color: root.foreground
            fill: root.selected ? 1 : 0
            fontStyle: Tokens.font.icon.size(Math.max(10, Math.round(Tokens.font.label.medium.pointSize * 1.1))).build()

            Behavior on fill {
                enabled: Tokens.anim.enabled

                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        StyledText {
            text: root.label
            color: root.foreground
            font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
        }

        StyledRect {
            visible: root.count > 0
            implicitWidth: countText.implicitWidth + Tokens.padding.small * 2
            implicitHeight: countText.implicitHeight + Tokens.padding.extraSmall

            radius: Tokens.rounding.full
            color: root.selected ? Qt.alpha(Colours.palette.m3onSecondaryContainer, 0.14) : Colours.layer(Colours.palette.m3surfaceContainerHighest, 1)

            StyledText {
                id: countText

                anchors.centerIn: parent
                text: String(root.count)
                color: root.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.builders.small.weight(Font.DemiBold).build()
            }
        }
    }
}
