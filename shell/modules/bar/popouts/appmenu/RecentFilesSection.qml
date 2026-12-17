pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    required property var entries
    property real scaleOffset: 1.0
    property real fontScale: 1.0

    signal openRequested(entry: var)

    Layout.fillWidth: true
    implicitHeight: recentLayout.implicitHeight + Tokens.padding.medium * 2 * root.scaleOffset
    radius: Tokens.rounding.medium * root.scaleOffset
    color: Colours.tPalette.m3surfaceContainer
    clip: true
    visible: root.entries.length > 0

    ColumnLayout {
        id: recentLayout

        width: parent.width - Tokens.padding.medium * 2 * root.scaleOffset
        x: Tokens.padding.medium * root.scaleOffset
        y: Tokens.padding.medium * root.scaleOffset
        spacing: Tokens.spacing.extraSmall * root.scaleOffset

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.extraSmall * root.scaleOffset
            elide: Text.ElideRight
            text: qsTr("Recent files")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).build()
        }

        Repeater {
            model: ScriptModel {
                values: [...root.entries]
            }

            delegate: StyledRect {
                id: recentRow

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 32 * root.scaleOffset
                radius: Tokens.rounding.small * root.scaleOffset
                color: "transparent"

                StateLayer {
                    anchors.fill: parent
                    radius: recentRow.radius
                    onClicked: root.openRequested(recentRow.modelData)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.small * root.scaleOffset
                    anchors.rightMargin: Tokens.padding.small * root.scaleOffset
                    spacing: Tokens.spacing.small * root.scaleOffset

                    MaterialIcon {
                        text: "description"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.builders.small.size(16 * root.scaleOffset).build()
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: recentRow.modelData?.name ?? ""
                        font: Tokens.font.body.builders.small.size(Tokens.font.body.small.pointSize * root.fontScale).build()
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
