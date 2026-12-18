pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

RowLayout {
    id: root

    property string subtitle: ""
    property int unreadCount: 0
    property bool showReleaseNotes: false
    property bool revealed: true
    property bool entranceAnimate: false
    readonly property string unreadSummary: root.unreadCount === 1 ? qsTr("1 unread update") : qsTr("%1 unread updates").arg(root.unreadCount)
    readonly property string unreadLabel: root.unreadCount === 1 ? qsTr("1 new update") : qsTr("%1 new updates").arg(root.unreadCount)

    signal releaseNotesRequested()
    signal closeRequested()

    Layout.fillWidth: true
    opacity: root.revealed ? 1 : 0
    spacing: Tokens.spacing.medium

    Behavior on opacity {
        enabled: root.entranceAnimate && Tokens.anim.enabled

        Anim {
            type: Anim.FastEffects
        }
    }

    Logo {
        Layout.preferredWidth: 52
        Layout.preferredHeight: 37
        Layout.alignment: Qt.AlignVCenter
        showBadge: false
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: 1

        StyledText {
            text: qsTr("What's New")
            color: Colours.palette.m3onSurface
            font: Tokens.font.title.builders.large.weight(Font.DemiBold).build()
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.subtitle !== ""
            text: root.subtitle
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
            elide: Text.ElideRight
        }
    }

    StyledRect {
        id: unreadPill

        readonly property bool hasUnread: root.unreadCount > 0

        Layout.alignment: Qt.AlignVCenter
        implicitWidth: unreadRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: 34
        radius: Tokens.rounding.full
        color: unreadPill.hasUnread ? Colours.palette.m3primaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
        antialiasing: true

        Accessible.role: Accessible.StaticText
        Accessible.name: unreadPill.hasUnread ? root.unreadSummary : qsTr("All updates read")

        RowLayout {
            id: unreadRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            StyledRect {
                visible: unreadPill.hasUnread
                Layout.alignment: Qt.AlignVCenter
                width: 7
                height: 7
                radius: Tokens.rounding.full
                color: Colours.palette.m3primary
            }

            MaterialIcon {
                visible: !unreadPill.hasUnread
                text: "check_circle"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.size(Math.max(10, Math.round(Tokens.font.label.medium.pointSize * 1.15))).build()
                fill: 1
            }

            StyledText {
                text: unreadPill.hasUnread ? (root.unreadCount > 9 ? qsTr("9+ new") : root.unreadLabel) : qsTr("All caught up")
                color: unreadPill.hasUnread ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
            }
        }
    }

    WhatsNewIconAction {
        visible: root.showReleaseNotes
        description: qsTr("Release notes")
        icon: "open_in_new"
        onClicked: root.releaseNotesRequested()
    }

    WhatsNewIconAction {
        description: qsTr("Close")
        icon: "close"
        onClicked: root.closeRequested()
    }
}
