pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    required property var check
    property bool busy: false
    property bool scanning: false
    property var outcome: null
    property bool expanded: false

    readonly property var fix: root.check.fix ?? null
    readonly property bool canFix: root.fix !== null && root.fix !== undefined
        && (root.fix.kind === "auto" || root.fix.kind === "explicit")
        && String(root.fix.action ?? "") !== ""
    readonly property bool canUi: root.fix !== null && root.fix !== undefined && String(root.fix.ui ?? "") !== ""
    readonly property bool canOpenSecondary: root.canFix && root.canUi
    readonly property string command: root.fix === null || root.fix === undefined ? "" : String(root.fix.command ?? "")
    readonly property var evidenceLines: root.check.evidence ?? []
    readonly property string docsText: String(root.check.docs ?? "")
    readonly property string outcomeMessage: root.outcome !== null && root.outcome !== undefined && root.outcome.ok === false
        ? String(root.outcome.message ?? "") : ""
    readonly property bool failed: root.outcomeMessage !== ""
    readonly property bool succeeded: root.outcome !== null && root.outcome !== undefined && root.outcome.ok === true
    readonly property bool hasDetails: root.evidenceLines.length > 0 || root.docsText !== "" || root.command !== ""
    readonly property color accent: root.check.status === "error" ? Colours.palette.m3error : Colours.palette.m3tertiary
    readonly property string statusIcon: root.check.status === "error" ? "error" : "warning"

    signal fixRequested(var issue)
    signal uiRequested(var fix)
    signal copyRequested(string text)

    function uiLabel(fix): string {
        switch (fix === null || fix === undefined ? "" : String(fix.ui ?? "")) {
        case "open_config":
            return qsTr("Open config");
        case "open_folder":
            return qsTr("Open folder");
        case "open_page":
            return qsTr("Open page");
        case "open_log":
            return qsTr("Open log");
        default:
            return fix !== null && fix !== undefined && String(fix.label ?? "") !== "" ? fix.label : qsTr("Open");
        }
    }

    function statusLabel(): string {
        return root.check.status === "error" ? qsTr("Error") : qsTr("Warning");
    }

    Layout.fillWidth: true
    Layout.bottomMargin: Tokens.spacing.extraSmall
    implicitHeight: content.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer
    border.width: 1
    border.color: Qt.alpha(root.accent, 0.28)

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledRect {
                Layout.alignment: Qt.AlignTop
                implicitWidth: 40
                implicitHeight: 40
                radius: Tokens.rounding.full
                color: Qt.alpha(root.accent, 0.15)

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.statusIcon
                    color: root.accent
                    fontStyle: Tokens.font.icon.medium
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
                        text: root.check.title
                        font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.m3onSurface
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Badge {
                        Layout.alignment: Qt.AlignTop
                        text: root.statusLabel()
                        error: root.check.status === "error"
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.check.detail
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                    wrapMode: Text.Wrap
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.succeeded
            text: qsTr("Fixed")
            color: Colours.palette.m3primary
            font: Tokens.font.label.medium
        }

        StyledRect {
            Layout.fillWidth: true
            visible: root.failed
            implicitHeight: errorLabel.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: Qt.alpha(Colours.palette.m3error, 0.12)

            StyledText {
                id: errorLabel

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.small
                text: root.outcomeMessage
                color: Colours.palette.m3error
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            CircularIndicator {
                visible: root.busy
                running: root.busy
                implicitSize: Tokens.font.body.medium.pointSize * 1.8
                strokeWidth: Tokens.padding.extraSmall * 0.75
                fgColour: root.accent
                bgColour: Qt.alpha(root.accent, 0.18)
            }

            TextButton {
                visible: root.canFix || root.canUi
                text: {
                    if (root.canFix)
                        return root.busy ? qsTr("Fixing…") : (String(root.fix.label ?? "") || qsTr("Fix"));
                    return String(root.fix.label ?? "") || root.uiLabel(root.fix);
                }
                type: TextButton.Filled
                enabled: !root.busy && !root.scanning
                onClicked: {
                    if (root.canFix)
                        root.fixRequested(root.check);
                    else
                        root.uiRequested(root.fix);
                }
            }

            TextButton {
                visible: root.canOpenSecondary
                text: root.uiLabel(root.fix)
                type: TextButton.Text
                enabled: !root.scanning
                onClicked: root.uiRequested(root.fix);
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                visible: root.hasDetails
                text: root.expanded ? qsTr("Hide details") : qsTr("Details")
                type: root.canFix || root.canUi ? TextButton.Text : TextButton.Tonal
                onClicked: root.expanded = !root.expanded
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.expanded
            spacing: Tokens.spacing.extraSmall

            Repeater {
                model: root.evidenceLines

                delegate: RowLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.alignment: Qt.AlignTop
                        text: "•"
                        color: Colours.palette.m3outline
                        font: Tokens.font.body.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: String(modelData ?? "")
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        wrapMode: Text.Wrap
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.docsText !== ""
                text: qsTr("Troubleshooting: %1").arg(root.docsText)
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.command !== ""
                spacing: Tokens.spacing.small

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: commandLabel.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.medium
                    color: Colours.tPalette.m3surfaceContainerHigh

                    StyledText {
                        id: commandLabel

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.padding.small
                        text: root.command
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        wrapMode: Text.WrapAnywhere
                    }
                }

                IconButton {
                    icon: "content_copy"
                    type: IconButton.Text
                    onClicked: root.copyRequested(root.command)
                }
            }
        }
    }
}
