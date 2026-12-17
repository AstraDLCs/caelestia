pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    required property string title
    required property string detail
    required property string icon
    required property color accent
    required property real progress
    required property var summary
    required property bool scanning
    required property bool fixingAll
    required property bool canFixAll
    required property string lastChecked

    readonly property var chips: {
        const out = [];
        const summary = root.summary || {};
        const error = Number(summary.error || 0);
        const warning = Number(summary.warning || 0);
        const ok = Number(summary.ok || 0);
        const skipped = Number(summary.skipped || 0);
        const fixed = Number(summary.fixed || 0);
        if (error > 0)
            out.push({ text: error === 1 ? qsTr("1 error") : qsTr("%1 errors").arg(error), colour: Colours.palette.m3error });
        if (warning > 0)
            out.push({ text: warning === 1 ? qsTr("1 warning") : qsTr("%1 warnings").arg(warning), colour: Colours.palette.m3tertiary });
        if (ok > 0)
            out.push({ text: qsTr("%1 passed").arg(ok), colour: Colours.palette.m3primary });
        if (skipped > 0)
            out.push({ text: qsTr("%1 skipped").arg(skipped), colour: Colours.palette.m3onSurfaceVariant });
        if (fixed > 0)
            out.push({ text: qsTr("%1 fixed").arg(fixed), colour: Colours.palette.m3primary });
        return out;
    }

    signal runRequested
    signal fixAllRequested

    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + Tokens.padding.largeIncreased * 2
    radius: Tokens.rounding.extraLarge
    color: Colours.tPalette.m3surfaceContainer
    border.width: 1
    border.color: Qt.alpha(root.accent, 0.35)

    RowLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.large

        CircularProgress {
            id: gauge

            Layout.alignment: Qt.AlignVCenter
            implicitSize: 116
            value: root.progress
            fgColour: root.accent
            bgColour: Qt.alpha(root.accent, 0.16)
            strokeWidth: Tokens.padding.small
            padding: Tokens.padding.extraSmall
            hasEndIndicator: false

            Behavior on clampedVal {
                Anim {}
            }

            MaterialIcon {
                anchors.centerIn: parent
                text: root.icon
                color: root.accent
                fontStyle: Tokens.font.icon.extraLarge
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.title
                    font: Tokens.font.title.large
                    color: Colours.palette.m3onSurface
                    wrapMode: Text.Wrap
                }

                CircularIndicator {
                    visible: root.scanning || root.fixingAll
                    running: root.scanning || root.fixingAll
                    implicitSize: Tokens.font.body.large.pointSize * 1.8
                    strokeWidth: Tokens.padding.extraSmall * 0.75
                    fgColour: root.accent
                    bgColour: Qt.alpha(root.accent, 0.18)
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.detail
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                wrapMode: Text.Wrap
            }

            Flow {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Repeater {
                    model: root.chips

                    delegate: StyledRect {
                        required property var modelData

                        implicitWidth: chipLabel.implicitWidth + Tokens.padding.small * 2
                        implicitHeight: chipLabel.implicitHeight + Tokens.padding.extraSmall
                        radius: Tokens.rounding.full
                        color: Qt.alpha(modelData.colour, 0.14)

                        StyledText {
                            id: chipLabel

                            anchors.centerIn: parent
                            text: modelData.text
                            color: modelData.colour
                            font: Tokens.font.label.small
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.lastChecked
                    font: Tokens.font.label.small
                    color: Colours.palette.m3outline
                    elide: Text.ElideRight
                }

                TextButton {
                    visible: root.canFixAll || root.fixingAll
                    text: root.fixingAll ? qsTr("Fixing…") : qsTr("Fix all")
                    type: TextButton.Tonal
                    enabled: !root.scanning && !root.fixingAll
                    onClicked: root.fixAllRequested()
                }

                TextButton {
                    text: root.scanning ? qsTr("Checking…") : qsTr("Run checks")
                    type: TextButton.Filled
                    enabled: !root.scanning
                    onClicked: root.runRequested()
                }
            }
        }
    }
}
