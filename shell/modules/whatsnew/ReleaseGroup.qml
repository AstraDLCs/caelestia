pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

ColumnLayout {
    id: root

    required property var group
    property var hero: null
    property bool showHero: false
    property bool latest: false
    property var acknowledged: []
    property string expandedId: ""
    property bool heroRevealed: true
    property bool listRevealed: true
    property bool entranceAnimate: false
    property bool wide: true
    property bool autoplay: true

    signal previewToggled(var entry, var card)
    signal openSettings(var entry)
    signal openUrl(var entry)

    visible: root.showHero || root.group.sections.length > 0
    Layout.fillWidth: true
    spacing: Tokens.spacing.large

    RowLayout {
        visible: !root.latest
        Layout.fillWidth: true
        Layout.topMargin: root.latest ? 0 : Tokens.spacing.extraLarge
        spacing: Tokens.spacing.small

        StyledText {
            text: qsTr("Version %1").arg(root.group.version)
            color: Colours.palette.m3onSurface
            font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
        }

        StyledText {
            text: root.group.date
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.medium
        }

        Item {
            Layout.fillWidth: true
        }

        StyledText {
            text: root.group.count === 1 ? qsTr("1 change") : qsTr("%1 changes").arg(root.group.count)
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.medium
        }
    }

    ReleaseHero {
        visible: root.showHero && root.hero !== null
        entry: root.hero ? root.hero.entry : null
        info: root.hero ? root.hero.info : null
        unread: root.hero !== null && !root.acknowledged.includes(root.hero.entry.revision)
        mediaSource: root.hero ? root.hero.mediaSource : ""
        mediaIsVideo: root.hero ? root.hero.mediaIsVideo : false
        autoplay: root.autoplay
        revealed: root.heroRevealed
        entranceAnimate: root.entranceAnimate
        onOpenSettings: {
            if (root.hero)
                root.openSettings(root.hero.entry);
        }
        onOpenUrl: {
            if (root.hero)
                root.openUrl(root.hero.entry);
        }
    }

    Repeater {
        model: root.group.sections

        delegate: ColumnLayout {
            id: section

            required property var modelData
            required property int index

            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: section.index === 0 ? 0 : Tokens.spacing.small
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: section.modelData.info.icon
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.small
                    fill: 1
                }

                StyledText {
                    text: section.modelData.info.label
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.builders.medium.weight(Font.DemiBold).capitalisation(Font.AllUppercase).letterSpacing(0.6).build()
                }

                StyledText {
                    text: String(section.modelData.entries.length)
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                    opacity: 0.75
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Colours.palette.m3outlineVariant
                    opacity: 0.5
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: root.wide ? 2 : 1
                columnSpacing: Tokens.spacing.medium
                rowSpacing: Tokens.spacing.medium

                Repeater {
                    model: section.modelData.entries

                    delegate: EntryCard {
                        required property var modelData
                        required property int index

                        entry: modelData.entry
                        info: modelData.info
                        unread: !root.acknowledged.includes(modelData.entry.revision)
                        mediaSource: modelData.mediaSource
                        mediaIsVideo: modelData.mediaIsVideo
                        expanded: root.expandedId === modelData.entry.id
                        autoplay: root.autoplay
                        revealed: root.listRevealed
                        entranceAnimate: root.entranceAnimate
                        revealIndex: index
                        onPreviewToggled: card => root.previewToggled(modelData.entry, card)
                        onOpenSettings: root.openSettings(modelData.entry)
                        onOpenUrl: root.openUrl(modelData.entry)
                    }
                }
            }
        }
    }
}
