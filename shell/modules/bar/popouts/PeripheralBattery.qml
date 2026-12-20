pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config
import qs.components
import qs.services

ColumnLayout {
    id: root

    property real scaleOffset: 1.0
    property real fontScale: 1.0
    property bool _isSidebarOpen: false

    spacing: Tokens.spacing.small * scaleOffset

    Repeater {
        model: ScriptModel {
            values: DeviceBatteries.batteries
        }

        RowLayout {
            id: peripheralRow

            required property var modelData

            Layout.fillWidth: true
            spacing: Tokens.spacing.small * root.scaleOffset

            MaterialIcon {
                text: DeviceBatteries.glyph(peripheralRow.modelData.type)
                color: Colours.palette.m3onSurface
                fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: (peripheralRow.modelData.model || "Device") + ": " + Math.round(peripheralRow.modelData.percentage * 100) + "%"
                font.pointSize: Tokens.font.body.medium.pointSize * root.fontScale
            }
        }
    }
}
