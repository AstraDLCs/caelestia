pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

StyledRect {
    id: root

    required property var entry
    required property var info
    required property bool unread
    property url mediaSource: ""
    property bool mediaIsVideo: false
    property bool expanded: false
    property bool autoplay: true
    property bool revealed: true
    property bool entranceAnimate: false
    property int revealIndex: 0

    signal previewToggled(var card)
    signal openSettings()
    signal openUrl()

    readonly property bool hasMedia: root.entry ? !!root.entry.mediaUrl : false
    readonly property bool hasSettings: root.entry ? root.entry.settingsPage !== undefined && root.entry.settingsPage !== null && root.entry.settingsPage !== "" : false
    readonly property bool hasUrl: root.entry ? root.entry.url !== undefined && root.entry.url !== null && root.entry.url !== "" : false
    readonly property bool hasActions: root.hasSettings || root.hasUrl

    property real entrance: 1

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumWidth: 0
    implicitHeight: content.implicitHeight + Tokens.padding.large * 2

    radius: Tokens.rounding.largeIncreased
    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
    border.width: 1
    border.color: Colours.palette.m3outlineVariant
    antialiasing: true

    opacity: root.entrance
    transform: Translate {
        y: (1 - root.entrance) * 12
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
        revealTimer.interval = Math.min(root.revealIndex, 8) * 25;
        revealTimer.restart();
    }

    Behavior on entrance {
        enabled: root.entranceAnimate && Tokens.anim.enabled

        Anim {
            type: Anim.FastEffects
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

    ColumnLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledRect {
                id: iconTile

                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                Layout.alignment: Qt.AlignTop
                radius: Tokens.rounding.medium
                color: root.info ? root.info.container : Colours.palette.m3surfaceContainerHighest
                antialiasing: true

                MaterialIcon {
                    anchors.centerIn: parent
                    text: root.entry && root.entry.icon ? root.entry.icon : "new_releases"
                    color: root.info ? root.info.onContainer : Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                    fill: 1
                }

                StyledRect {
                    id: unreadDot

                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: -3
                    anchors.rightMargin: -3
                    width: 12
                    height: 12
                    radius: Tokens.rounding.full
                    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
                    opacity: root.unread ? 1 : 0
                    scale: root.unread ? 1 : 0.5

                    StyledRect {
                        anchors.centerIn: parent
                        width: 7
                        height: 7
                        radius: Tokens.rounding.full
                        color: Colours.palette.m3primary
                    }

                    Behavior on opacity {
                        enabled: Tokens.anim.enabled

                        Anim {
                            type: Anim.FastEffects
                        }
                    }

                    Behavior on scale {
                        enabled: Tokens.anim.enabled

                        Anim {
                            type: Anim.FastEffects
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: Tokens.spacing.extraSmall

                CategoryPill {
                    Layout.alignment: Qt.AlignLeft
                    info: root.info
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.entry ? root.entry.title : ""
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.entry ? root.entry.description : ""
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.medium
                    wrapMode: Text.WordWrap
                    lineHeight: 1.25
                }
            }

            IconAction {
                visible: root.hasMedia
                Layout.alignment: Qt.AlignTop
                description: root.expanded ? qsTr("Hide preview") : qsTr("Show preview")
                icon: "expand_more"
                rotation: root.expanded ? 180 : 0
                onClicked: root.previewToggled(root)

                Behavior on rotation {
                    enabled: Tokens.anim.enabled

                    Anim {
                        type: Anim.FastSpatial
                    }
                }
            }
        }

        Item {
            id: previewClip

            Layout.fillWidth: true
            implicitHeight: root.expanded && root.hasMedia ? entryMedia.implicitHeight : 0
            visible: root.hasMedia && (root.expanded || implicitHeight > 0.01)
            clip: true

            Behavior on implicitHeight {
                enabled: Tokens.anim.enabled

                Anim {
                    type: Anim.FastSpatial
                }
            }

            EntryMedia {
                id: entryMedia

                x: 0
                y: 0
                width: content.width
                source: root.mediaSource
                isVideo: root.mediaIsVideo
                active: root.expanded || previewClip.height > 1
                autoplay: root.autoplay
                transparent: root.entry && root.entry.mediaTransparent === true
                caption: root.entry && root.entry.mediaCaption ? root.entry.mediaCaption : ""
                accessibleLabel: root.entry && root.entry.title ? root.entry.title : ""
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: root.hasActions
            spacing: Tokens.spacing.extraSmall

            IconTextButton {
                visible: root.hasSettings
                text: qsTr("Open in Settings")
                icon: "settings"
                type: TextButton.Text
                font: Tokens.font.label.large
                horizontalPadding: Tokens.padding.small
                verticalPadding: Tokens.padding.medium
                onClicked: root.openSettings()
            }

            IconTextButton {
                visible: root.hasUrl
                text: qsTr("Learn more")
                icon: "open_in_new"
                type: TextButton.Text
                font: Tokens.font.label.large
                horizontalPadding: Tokens.padding.small
                verticalPadding: Tokens.padding.medium
                onClicked: root.openUrl()
            }
        }
    }

    component IconAction: IconButton {
        id: action

        property string description: ""

        type: IconButton.Tonal
        padding: Tokens.padding.medium
        accessibleName: action.description

        Loader {
            asynchronous: true
            active: action.description !== ""
            width: 0
            height: 0

            sourceComponent: Component {
                Tooltip {
                    target: action
                    text: action.description
                }
            }
        }
    }
}
