pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

StyledRect {
    id: root

    required property var group
    property bool expanded: false

    readonly property var checks: root.group.checks ?? []
    readonly property int errors: Number(root.group.errors ?? 0)
    readonly property int warnings: Number(root.group.warnings ?? 0)
    readonly property int passed: root.checks.filter(check => check.status === "ok").length
    readonly property color accent: root.errors > 0 ? Colours.palette.m3error : (root.warnings > 0 ? Colours.palette.m3tertiary : Colours.palette.m3primary)
    readonly property string statusIcon: root.errors > 0 ? "error" : (root.warnings > 0 ? "warning" : "check_circle")
    readonly property string summaryText: {
        if (root.errors === 0 && root.warnings === 0) {
            if (root.checks.length > 0 && root.passed === root.checks.length)
                return root.checks.length === 1 ? qsTr("1 check passed") : qsTr("%1 checks passed").arg(root.checks.length);
            return root.checks.length === 1 ? qsTr("1 check") : qsTr("%1 checks").arg(root.checks.length);
        }
        const parts = [];
        if (root.errors > 0)
            parts.push(root.errors === 1 ? qsTr("1 error") : qsTr("%1 errors").arg(root.errors));
        if (root.warnings > 0)
            parts.push(root.warnings === 1 ? qsTr("1 warning") : qsTr("%1 warnings").arg(root.warnings));
        if (root.passed > 0)
            parts.push(qsTr("%1 passed").arg(root.passed));
        return parts.join(" · ");
    }

    signal toggleRequested

    function statusLabel(status): string {
        switch (status) {
        case "error":
            return qsTr("Error");
        case "warning":
            return qsTr("Warning");
        case "ok":
            return qsTr("OK");
        case "info":
            return qsTr("Info");
        case "skipped":
            return qsTr("Skipped");
        default:
            return "";
        }
    }

    function statusIconFor(status): string {
        switch (status) {
        case "error":
            return "error";
        case "warning":
            return "warning";
        case "ok":
            return "check_circle";
        case "info":
            return "info";
        case "skipped":
            return "remove_circle_outline";
        default:
            return "help";
        }
    }

    function statusColour(status): color {
        switch (status) {
        case "error":
            return Colours.palette.m3error;
        case "warning":
            return Colours.palette.m3tertiary;
        case "ok":
            return Colours.palette.m3primary;
        default:
            return Colours.palette.m3onSurfaceVariant;
        }
    }

    Layout.fillWidth: true
    Layout.bottomMargin: Tokens.spacing.extraSmall
    implicitHeight: content.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        Item {
            id: header

            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: root.group.category + ", " + root.summaryText
            Accessible.onPressAction: root.toggleRequested()

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    root.toggleRequested();
                    event.accepted = true;
                }
            }

            StateLayer {
                radius: Tokens.rounding.medium
                onClicked: root.toggleRequested()
            }

            Rectangle {
                anchors.fill: parent
                radius: Tokens.rounding.medium
                color: "transparent"
                border.width: 2
                border.color: Colours.palette.m3primary
                visible: header.activeFocus
                z: 1
            }

            RowLayout {
                id: headerRow

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: root.statusIcon
                    color: root.accent
                    fontStyle: Tokens.font.icon.medium
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: root.group.category
                        font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.summaryText
                        font: Tokens.font.label.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }

                MaterialIcon {
                    text: "expand_more"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                    rotation: root.expanded ? 180 : 0

                    Behavior on rotation {
                        Anim {}
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.expanded
            spacing: Tokens.spacing.small

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Colours.palette.m3outlineVariant
            }

            Repeater {
                model: root.checks

                delegate: RowLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        Layout.alignment: Qt.AlignTop
                        text: root.statusIconFor(modelData.status)
                        color: root.statusColour(modelData.status)
                        fontStyle: Tokens.font.icon.small
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.title
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.body.small
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: modelData.detail
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.small
                            wrapMode: Text.Wrap
                        }
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignTop
                        text: root.statusLabel(modelData.status)
                        color: root.statusColour(modelData.status)
                        font: Tokens.font.label.small
                    }
                }
            }
        }
    }
}
