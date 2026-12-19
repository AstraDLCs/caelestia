pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

RowLayout {
    id: root

    property int unreadCount: 0
    property bool showAfterUpdate: true
    property bool revealed: true
    property bool entranceAnimate: false

    signal showAfterUpdateToggled(bool show)
    signal markAllReadRequested()
    signal closeRequested()

    Layout.fillWidth: true
    Layout.topMargin: Tokens.spacing.medium
    Layout.bottomMargin: Tokens.spacing.extraSmall
    spacing: Tokens.spacing.medium
    opacity: root.revealed ? 1 : 0

    Behavior on opacity {
        enabled: root.entranceAnimate && Tokens.anim.enabled

        Anim {
            type: Anim.FastEffects
        }
    }

    StyledText {
        Layout.alignment: Qt.AlignVCenter
        Layout.maximumWidth: 180
        text: qsTr("Show after updates")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.medium
        elide: Text.ElideRight
    }

    StyledSwitch {
        id: showSwitch

        Layout.alignment: Qt.AlignVCenter
        text: qsTr("Show after updates")
        checked: root.showAfterUpdate
        onToggled: root.showAfterUpdateToggled(showSwitch.checked)
    }

    Item {
        Layout.fillWidth: true
    }

    TextButton {
        visible: root.unreadCount > 0
        Layout.alignment: Qt.AlignVCenter
        text: qsTr("Mark all as read")
        type: TextButton.Text
        font: Tokens.font.label.large
        horizontalPadding: Tokens.padding.medium
        verticalPadding: Tokens.padding.medium
        onClicked: root.markAllReadRequested()
    }

    TextButton {
        Layout.alignment: Qt.AlignVCenter
        text: qsTr("Got it")
        type: TextButton.Filled
        font: Tokens.font.label.large
        horizontalPadding: Tokens.padding.large
        verticalPadding: Tokens.padding.medium
        onClicked: root.closeRequested()
    }
}
