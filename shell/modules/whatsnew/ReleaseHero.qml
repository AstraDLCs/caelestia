pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

Item {
    id: root

    required property var entry
    required property var info
    required property bool unread
    property url mediaSource: ""
    property bool mediaIsVideo: false
    property bool autoplay: true
    property bool revealed: true
    property bool entranceAnimate: false

    signal openSettings()
    signal openUrl()

    readonly property bool hasMedia: root.entry ? !!root.entry.mediaUrl : false
    readonly property bool hasSettings: root.entry ? root.entry.settingsPage !== undefined && root.entry.settingsPage !== null && root.entry.settingsPage !== "" : false
    readonly property bool hasUrl: root.entry ? root.entry.url !== undefined && root.entry.url !== null && root.entry.url !== "" : false
    readonly property bool hasActions: root.hasSettings || root.hasUrl
    readonly property bool wide: root.width >= 640
    readonly property real visualWidth: Math.min(320, Math.max(220, root.width * 0.34))

    property real entrance: 1

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: surface.implicitHeight

    opacity: root.entrance
    transform: Translate {
        y: (1 - root.entrance) * 16
    }

    onRevealedChanged: {
        if (!root.revealed) {
            revealTimer.stop();
            root.entrance = 0;
            return;
        }
        if (!root.entranceAnimate || !Tokens.anim.enabled) {
            revealTimer.stop();
            root.entrance = 1;
            return;
        }
        root.entrance = 0;
        revealTimer.restart();
    }

    Behavior on entrance {
        enabled: root.entranceAnimate && Tokens.anim.enabled

        Anim {
            type: Anim.FastSpatial
        }
    }

    Timer {
        id: revealTimer

        interval: 0

        onTriggered: root.entrance = 1
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: root.entry ? root.entry.title : ""
    Accessible.description: {
        const parts = [];
        if (root.info && root.info.label)
            parts.push(root.info.label);
        if (root.unread)
            parts.push(qsTr("Unread"));
        if (root.entry && root.entry.description)
            parts.push(root.entry.description);
        return parts.join(", ");
    }

    Elevation {
        anchors.fill: surface
        level: 1
        radius: surface.radius
    }

    StyledClippingRect {
        id: surface

        width: parent.width
        height: implicitHeight
        implicitHeight: content.implicitHeight + Tokens.padding.largeIncreased * 2
        radius: Tokens.rounding.extraLarge
        color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.alpha(Colours.palette.m3primaryContainer, 0.42)
                }
                GradientStop {
                    position: 0.7
                    color: Qt.alpha(Colours.palette.m3surfaceContainerHigh, 0)
                }
            }
        }

        StyledRect {
            width: 280
            height: 280
            x: -surface.width * 0.18
            y: -surface.height * 0.45
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3primary, 0.16)
        }

        StyledRect {
            width: 220
            height: 220
            x: surface.width - width * 0.55
            y: surface.height - height * 0.5
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.m3tertiary, 0.14)
        }

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: 0

            GridLayout {
                Layout.fillWidth: true
                columns: root.wide ? 2 : 1
                columnSpacing: Tokens.spacing.largeIncreased
                rowSpacing: Tokens.spacing.large

                HeroCopy {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 0
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignVCenter
                }

                EntryMedia {
                    visible: root.hasMedia
                    Layout.fillWidth: !root.wide
                    Layout.preferredWidth: root.wide ? root.visualWidth : -1
                    Layout.alignment: Qt.AlignVCenter
                    source: root.mediaSource
                    isVideo: root.mediaIsVideo
                    active: root.hasMedia
                    autoplay: root.autoplay
                    hero: true
                    transparent: root.entry && root.entry.mediaTransparent === true
                    caption: root.entry && root.entry.mediaCaption ? root.entry.mediaCaption : ""
                    accessibleLabel: root.entry && root.entry.title ? root.entry.title : ""
                }

                Item {
                    visible: !root.hasMedia
                    Layout.fillWidth: !root.wide
                    Layout.preferredWidth: root.wide ? root.visualWidth : -1
                    Layout.preferredHeight: root.wide ? 236 : 168
                    Layout.alignment: Qt.AlignVCenter

                    Accessible.role: Accessible.NoRole

                    StyledClippingRect {
                        id: glyphSurface

                        anchors.fill: parent
                        radius: Tokens.rounding.extraLarge
                        color: root.info ? root.info.container : Colours.palette.m3primaryContainer

                        StyledRect {
                            width: parent.width * 0.72
                            height: width
                            x: -width * 0.35
                            y: -height * 0.4
                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3primary, 0.24)
                        }

                        StyledRect {
                            width: parent.width * 0.56
                            height: width
                            x: parent.width - width * 0.68
                            y: parent.height - height * 0.5
                            radius: Tokens.rounding.full
                            color: Qt.alpha(Colours.palette.m3tertiary, 0.22)
                        }

                        MaterialIcon {
                            anchors.centerIn: parent
                            text: root.entry && root.entry.icon ? root.entry.icon : "new_releases"
                            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
                            fontStyle: Tokens.font.icon.size(root.wide ? 92 : 68).weight(Font.Medium).build()
                            fill: 1
                            opacity: 0.92
                            rotation: -7
                        }

                        MaterialIcon {
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.rightMargin: 24
                            anchors.topMargin: 22
                            text: "auto_awesome"
                            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
                            fontStyle: Tokens.font.icon.size(22).build()
                            fill: 1
                            opacity: 0.75
                        }

                        MaterialIcon {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 28
                            anchors.bottomMargin: 24
                            text: "auto_awesome"
                            color: root.info ? root.info.onContainer : Colours.palette.m3onPrimaryContainer
                            fontStyle: Tokens.font.icon.size(14).build()
                            fill: 1
                            opacity: 0.6
                        }
                    }
                }
            }
        }
    }

    component HeroCopy: ColumnLayout {
        id: copy

        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: Tokens.spacing.medium

        RowLayout {
            spacing: Tokens.spacing.small

            CategoryPill {
                info: root.info
            }

            RowLayout {
                visible: root.unread
                spacing: Tokens.spacing.extraSmall

                StyledRect {
                    Layout.alignment: Qt.AlignVCenter
                    width: 7
                    height: 7
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3primary
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: qsTr("Unread")
                    color: Colours.palette.m3primary
                    font: Tokens.font.label.builders.small.weight(Font.DemiBold).build()
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.maximumWidth: 560
            text: root.entry ? root.entry.title : ""
            color: Colours.palette.m3onSurface
            font: Tokens.font.headline.builders.small.weight(Font.DemiBold).build()
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.fillWidth: true
            Layout.maximumWidth: 560
            text: root.entry ? root.entry.description : ""
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.large
            wrapMode: Text.WordWrap
            lineHeight: 1.35
        }

        Flow {
            Layout.fillWidth: true
            visible: root.hasActions
            spacing: Tokens.spacing.small

            IconTextButton {
                visible: root.hasSettings
                text: qsTr("Open in Settings")
                icon: "settings"
                type: TextButton.Filled
                font: Tokens.font.label.large
                horizontalPadding: Tokens.padding.large
                verticalPadding: Tokens.padding.medium
                onClicked: root.openSettings()
            }

            IconTextButton {
                visible: !root.hasSettings && root.hasUrl
                text: qsTr("Learn more")
                icon: "open_in_new"
                type: TextButton.Filled
                font: Tokens.font.label.large
                horizontalPadding: Tokens.padding.large
                verticalPadding: Tokens.padding.medium
                onClicked: root.openUrl()
            }

            IconTextButton {
                visible: root.hasSettings && root.hasUrl
                text: qsTr("Learn more")
                icon: "open_in_new"
                type: TextButton.Text
                font: Tokens.font.label.large
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.medium
                onClicked: root.openUrl()
            }
        }
    }
}
