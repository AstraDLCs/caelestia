pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

ColumnLayout {
    id: root

    property string title
    property string description
    property string disabledReason
    property bool firstGroup: false

    readonly property bool hasHeading: root.title.length > 0
    readonly property bool hasDescription: root.description.length > 0

    default property alias content: inner.data
    property alias action: actionSlot.data

    function syncRows(): void {
        if (!inner || !root.visible)
            return;

        const rows = [];
        for (let i = 0; i < inner.children.length; i++) {
            const child = inner.children[i];
            if (!child || typeof child.attachToGroup !== "function" || !child.visible)
                continue;
            rows.push(child);
        }

        for (let i = 0; i < rows.length; i++)
            rows[i].attachToGroup(i, rows.length);
    }

    Layout.fillWidth: true
    spacing: Tokens.spacing.extraSmall
    onVisibleChanged: {
        if (root.visible)
            Qt.callLater(root.syncRows);
    }
    Component.onCompleted: Qt.callLater(root.syncRows)

    RowLayout {
        visible: root.hasHeading
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.small
        Layout.rightMargin: Tokens.padding.small
        Layout.topMargin: root.firstGroup ? 0 : Math.max(0, Tokens.spacing.large - root.spacing)
        Layout.bottomMargin: -(root.spacing - 4)
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            text: root.title
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.medium
            elide: Text.ElideRight
        }

        RowLayout {
            id: actionSlot

            spacing: Tokens.spacing.small
        }
    }

    StyledText {
        visible: root.hasDescription
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.small
        Layout.rightMargin: Tokens.padding.small
        text: root.description
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.label.small
        wrapMode: Text.Wrap
    }

    ColumnLayout {
        id: inner

        Layout.fillWidth: true
        spacing: 0
        opacity: root.enabled ? 1 : 0.5
        onChildrenChanged: Qt.callLater(root.syncRows)

        Behavior on opacity {
            Anim {}
        }
    }

    StyledText {
        visible: !root.enabled && root.disabledReason.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.small
        Layout.rightMargin: Tokens.padding.small
        text: root.disabledReason
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.label.small
        wrapMode: Text.Wrap
    }
}
