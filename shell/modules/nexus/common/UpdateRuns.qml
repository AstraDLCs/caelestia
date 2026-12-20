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

    required property var lines
    property int limit: 3

    property bool expanded: false

    readonly property var resultIcons: ({
        ok: "check_circle",
        "rolled-back": "history"
    })
    readonly property var resultColours: ({
        ok: Colours.palette.m3primary,
        "rolled-back": Colours.palette.m3onSurfaceVariant
    })
    readonly property var resultLabels: ({
        ok: qsTr("installed"),
        "rolled-back": qsTr("rolled back")
    })
    readonly property var rows: {
        const parsed = [];
        const count = root.expanded ? root.lines.length : Math.min(root.lines.length, root.limit);
        for (let i = 0; i < count; i++)
            parsed.push(root.parse(root.lines[i]));
        return parsed;
    }

    function parse(line): var {
        const parts = String(line).split("|");
        const when = parts[0] !== undefined && parts[0] !== "" ? new Date(parts[0]) : null;
        return {
            when: when !== null && !isNaN(when.getTime()) ? when.toLocaleString(Qt.locale(), Locale.ShortFormat) : "",
            from: parts[1] !== undefined ? parts[1] : "",
            to: parts[2] !== undefined ? parts[2] : "",
            channel: parts[3] !== undefined ? parts[3] : "",
            result: parts[4] !== undefined ? parts[4] : "",
            duration: parts[5] !== undefined ? parts[5] : ""
        };
    }

    function iconFor(result): string {
        return root.resultIcons[result] || "error";
    }

    function colourFor(result): color {
        return root.resultColours[result] || Colours.palette.m3error;
    }

    function labelFor(result): string {
        return root.resultLabels[result] || qsTr("failed");
    }

    function meta(row): string {
        const parts = [];
        if (row.when !== "")
            parts.push(row.when);
        if (row.duration !== "" && row.duration !== "0")
            parts.push(qsTr("%1 s").arg(row.duration));
        return parts.join(" · ");
    }

    implicitHeight: visible ? card.implicitHeight : 0
    visible: root.lines.length > 0

    ConnectedRect {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        first: true
        last: true
        implicitHeight: content.implicitHeight + Tokens.padding.medium * 2

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Recent updates")
                    font: Tokens.font.label.medium
                    color: Colours.palette.m3onSurface
                }

                TextButton {
                    visible: root.lines.length > root.limit
                    text: root.expanded ? qsTr("Less") : qsTr("More")
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.expanded = !root.expanded
                }
            }

            Repeater {
                model: root.rows

                delegate: RowLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    MaterialIcon {
                        fontStyle: Tokens.font.icon.small
                        text: root.iconFor(modelData.result)
                        color: root.colourFor(modelData.result)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: modelData.from !== "" ? qsTr("%1 → %2").arg(modelData.from).arg(modelData.to !== "" ? modelData.to : modelData.channel) : modelData.channel
                        font: NexusStyle.secondaryFont
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        text: root.labelFor(modelData.result)
                        font: NexusStyle.secondaryFont
                        color: root.colourFor(modelData.result)
                    }

                    StyledText {
                        text: root.meta(modelData)
                        font: NexusStyle.secondaryFont
                        color: Colours.palette.m3outline
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
