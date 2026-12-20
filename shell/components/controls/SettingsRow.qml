pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

ConnectedRect {
    id: root

    property string label
    property string subtext
    property string readout
    property string icon
    property string badge
    property color iconColour: Colours.palette.m3onSurfaceVariant
    property color subtextColour: Colours.palette.m3onSurfaceVariant
    property var reset
    // Rows that are a page's primary control (Wi-Fi, Bluetooth) ask for a larger
    // label; rows that need more air ask for more padding.
    property font font: Tokens.font.body.small
    property real horizontalPadding: Tokens.padding.largeIncreased
    property real verticalPadding: Tokens.padding.medium
    property bool rowClickable: false
    property bool rowActivatable: false
    property bool wrapSubtext: true

    default property alias trailing: trailingRow.data

    readonly property bool hasReadout: root.readout.length > 0

    signal clicked(event: var)

    Layout.fillWidth: true
    implicitHeight: rowLayout.implicitHeight + rowLayout.anchors.margins * 2

    Accessible.role: root.rowClickable ? Accessible.Button : Accessible.NoRole
    Accessible.name: root.rowClickable ? root.label + (root.hasReadout ? ", " + root.readout : "") : ""
    Accessible.onPressAction: root.clicked(null)

    border.width: root.activeFocus ? 2 : root.isSelected ? 2 : 0
    border.color: Colours.palette.m3primary
    activeFocusOnTab: root.rowActivatable

    Keys.onPressed: event => {
        if (!root.rowActivatable)
            return;
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.clicked(null);
            event.accepted = true;
        }
    }

    StateLayer {
        disabled: !root.rowClickable
        manualHoverOverride: root.isSelected
        onClicked: e => root.clicked(e)
    }

    RowLayout {
        id: rowLayout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: root.verticalPadding
        anchors.leftMargin: root.horizontalPadding
        anchors.rightMargin: root.horizontalPadding
        spacing: Tokens.spacing.medium

        MaterialIcon {
            visible: text.length > 0
            text: root.icon
            color: root.enabled ? root.iconColour : Colours.disabledContent
            fontStyle: Tokens.font.icon.medium
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: root.label
                    color: root.enabled ? Colours.palette.m3onSurface : Colours.disabledContent
                    font: root.font
                    elide: Text.ElideRight
                }

                Badge {
                    visible: text.length > 0
                    text: root.badge
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.subtext.length > 0
                text: root.subtext
                color: root.enabled ? root.subtextColour : Colours.disabledContent
                font: Tokens.font.label.small
                wrapMode: root.wrapSubtext ? Text.Wrap : Text.NoWrap
                elide: root.wrapSubtext ? Text.ElideNone : Text.ElideRight
            }
        }

        StyledText {
            visible: root.hasReadout
            text: root.readout
            color: root.enabled ? Colours.palette.m3onSurfaceVariant : Colours.disabledContent
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }

        RowLayout {
            id: trailingRow

            Layout.alignment: Qt.AlignVCenter
            spacing: Tokens.spacing.small
        }

        SettingResetButton {
            Layout.alignment: Qt.AlignVCenter
            options: root.reset
        }
    }
}
