pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

Item {
    id: root

    required property var status

    readonly property bool danger: root.status.danger === true
    readonly property color accent: root.danger ? Colours.palette.m3error : Colours.palette.m3primary
    readonly property bool hasChip: root.status.chip !== null
    readonly property bool hasPrimary: root.status.primary !== null && root.status.primary !== undefined
    readonly property bool hasSecondary: root.status.secondary !== null && root.status.secondary !== undefined
    readonly property bool compact: root.width < 420

    property string lastPhase: ""

    signal action(string key)

    implicitHeight: card.implicitHeight

    onStatusChanged: {
        if (root.status.phase === root.lastPhase)
            return;
        root.lastPhase = root.status.phase;
        content.opacity = 0.86;
        fade.restart();
    }

    NumberAnimation {
        id: fade

        target: content
        property: "opacity"
        to: 1
        duration: Tokens.anim.durations.expressiveFastEffects
        easing.type: Easing.OutCubic
    }

    ConnectedRect {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        first: true
        last: true
        implicitHeight: content.implicitHeight + Tokens.padding.largeIncreased * 2
        color: root.danger ? Qt.alpha(Colours.palette.m3error, 0.08) : Colours.tPalette.m3surfaceContainer

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                StyledRect {
                    visible: !root.compact
                    Layout.alignment: Qt.AlignTop
                    implicitWidth: 44
                    implicitHeight: 44
                    radius: Tokens.rounding.large
                    color: Qt.alpha(root.accent, 0.18)

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: root.status.icon
                        fontStyle: Tokens.font.icon.medium
                        color: root.accent
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: root.status.title
                            font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                            color: Colours.palette.m3onSurface
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        StyledRect {
                            visible: root.hasChip
                            Layout.alignment: Qt.AlignTop
                            implicitWidth: chipText.implicitWidth + Tokens.padding.small * 2
                            implicitHeight: chipText.implicitHeight + Tokens.padding.extraSmall
                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3error, 0.22)

                            StyledText {
                                id: chipText

                                anchors.centerIn: parent
                                text: root.hasChip ? root.status.chip.label : ""
                                font: Tokens.font.label.small
                                color: Colours.palette.m3error
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: root.status.detail
                        font: NexusStyle.secondaryFont
                        color: Colours.palette.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                        maximumLineCount: root.danger ? 3 : 2
                        elide: root.danger ? Text.ElideNone : Text.ElideRight
                    }
                }
            }

            UpdateProgress {
                Layout.fillWidth: true
                visible: root.status.showProgress === true
                stages: root.status.stages
                sentence: root.status.sentence
                fraction: root.status.progress
                accessibleText: root.status.sentence !== "" ? qsTr("%1, %2 percent").arg(root.status.sentence).arg(Math.round(root.status.progress * 100)) : ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.status.footnote
                    font: Tokens.font.label.small
                    color: Colours.palette.m3outline
                    elide: Text.ElideRight
                }

                IconTextButton {
                    visible: root.hasSecondary
                    text: root.hasSecondary ? root.status.secondary.label : ""
                    icon: root.hasSecondary ? root.status.secondary.icon : ""
                    spacing: root.hasSecondary && root.status.secondary.icon ? Tokens.spacing.small : 0
                    type: TextButton.Text
                    font: Tokens.font.body.small
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.small
                    onClicked: root.action(root.status.secondary.key)
                }

                IconTextButton {
                    visible: root.hasPrimary
                    text: root.hasPrimary ? root.status.primary.label : ""
                    icon: root.hasPrimary ? root.status.primary.icon : ""
                    type: TextButton.Filled
                    font: Tokens.font.body.small
                    horizontalPadding: Tokens.padding.large
                    verticalPadding: Tokens.padding.small
                    onClicked: root.action(root.status.primary.key)
                }
            }
        }
    }
}
