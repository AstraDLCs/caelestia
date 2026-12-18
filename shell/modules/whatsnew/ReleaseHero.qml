pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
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
    readonly property bool hasMedia: String(root.mediaSource) !== ""
    readonly property bool wide: root.width >= 640
    readonly property real visualWidth: Math.min(320, Math.max(220, root.width * 0.34))

    signal openSettings()
    signal openUrl()

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    implicitHeight: surface.implicitHeight

    opacity: presentation.entrance
    transform: Translate {
        y: (1 - presentation.entrance) * presentation.distance
    }

    EntryPresentation {
        id: presentation

        entry: root.entry
        info: root.info
        unread: root.unread
        revealed: root.revealed
        entranceAnimate: root.entranceAnimate
        animationsEnabled: Tokens.anim.enabled
        distance: 16
        animationDuration: Tokens.anim.durations.expressiveFastSpatial
        animationEasing: Tokens.anim.expressiveFastSpatial
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: root.entry ? root.entry.title : ""
    Accessible.description: presentation.accessibleDescription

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

                ReleaseGlyph {
                    visible: !root.hasMedia
                    Layout.fillWidth: !root.wide
                    Layout.preferredWidth: root.wide ? root.visualWidth : -1
                    Layout.preferredHeight: root.wide ? 236 : 168
                    Layout.alignment: Qt.AlignVCenter
                    info: root.info
                    icon: root.entry && root.entry.icon ? root.entry.icon : "new_releases"
                    wide: root.wide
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

        EntryActions {
            entry: root.entry
            prominent: true
            spacing: Tokens.spacing.small
            onOpenSettings: root.openSettings()
            onOpenUrl: root.openUrl()
        }
    }
}
