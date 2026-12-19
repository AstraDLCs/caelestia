pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

RowLayout {
    id: root

    property alias label: labelItem.text
    property real labelWidth: 88
    property alias labelColor: labelItem.color
    property alias value: input.text
    property string placeholder
    property string accessibleName
    property string previewIcon
    property alias previewIconColor: iconItem.color
    readonly property alias field: input

    signal valueEdited(value: string)
    signal editingFinished(value: string)

    Layout.fillWidth: true
    spacing: Tokens.spacing.medium

    StyledText {
        id: labelItem

        Layout.preferredWidth: root.labelWidth
        font: Tokens.font.body.small
        color: Colours.palette.m3onSurface
    }

    MaterialIcon {
        id: iconItem

        visible: root.previewIcon.length > 0
        text: root.previewIcon.length > 0 ? root.previewIcon : "help"
        color: Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.medium
    }

    StyledTextField {
        id: input

        type: StyledTextField.Boxed
        Layout.fillWidth: true
        horizontalAlignment: TextInput.AlignLeft
        Accessible.name: root.accessibleName
        placeholderText: text.length === 0 ? root.placeholder : ""
        onTextEdited: root.valueEdited(text)
        onEditingFinished: root.editingFinished(text)
    }
}
