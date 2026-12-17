pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.images
import qs.services

StyledRect {
    id: root

    required property var apps
    property real scaleOffset: 1.0
    property real fontScale: 1.0

    signal appChosen(address: string)
    signal launchRequested(entry: var)

    Layout.fillWidth: true
    implicitHeight: openAppsCol.implicitHeight + Tokens.padding.medium * 2 * root.scaleOffset
    radius: Tokens.rounding.medium * root.scaleOffset
    color: Colours.tPalette.m3surfaceContainer
    visible: root.apps.length > 0

    ColumnLayout {
        id: openAppsCol

        anchors.fill: parent
        anchors.margins: Tokens.padding.medium * root.scaleOffset
        spacing: Tokens.spacing.extraSmall * root.scaleOffset

        StyledText {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: qsTr("Open apps (%1)").arg(root.apps.length)
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.builders.medium.size(Tokens.font.label.medium.pointSize * root.fontScale).build()
        }

        Repeater {
            model: ScriptModel {
                values: [...root.apps]
            }

            delegate: StyledRect {
                id: appRow

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: 36 * root.scaleOffset
                radius: Tokens.rounding.small * root.scaleOffset
                color: modelData?.isCurrent ? Colours.tPalette.m3surfaceContainerHigh : "transparent"

                StateLayer {
                    anchors.fill: parent
                    radius: appRow.radius
                    onClicked: root.appChosen(appRow.modelData.primaryAddress)
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Tokens.padding.small * root.scaleOffset
                    anchors.rightMargin: Tokens.padding.small * root.scaleOffset
                    spacing: Tokens.spacing.small * root.scaleOffset

                    IconImage {
                        Layout.preferredWidth: 18 * root.scaleOffset
                        Layout.preferredHeight: 18 * root.scaleOffset
                        source: appRow.modelData?.iconSource ?? ""
                        asynchronous: true
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: appRow.modelData?.name ?? ""
                        font: Tokens.font.body.builders.small.size(Tokens.font.body.small.pointSize * root.fontScale).build()
                        color: appRow.modelData?.isCurrent ? Colours.palette.m3primary : Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        visible: (appRow.modelData?.count ?? 0) > 1
                        text: String(appRow.modelData?.count ?? "")
                        font: Tokens.font.label.builders.small.size(Tokens.font.label.small.pointSize * root.fontScale).build()
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    MaterialIcon {
                        visible: Boolean(appRow.modelData?.entry)
                        text: "add"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.builders.small.size(16 * root.scaleOffset).build()

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                mouse.accepted = true;
                                if (appRow.modelData?.entry)
                                    root.launchRequested(appRow.modelData.entry);
                            }
                        }
                    }
                }
            }
        }
    }
}
