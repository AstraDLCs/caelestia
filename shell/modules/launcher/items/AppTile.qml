pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

Item {
    id: root

    required property DesktopEntry modelData
    required property int index
    required property bool selected
    required property var browser
    property bool reorderable: false

    readonly property bool isFavourite: root.modelData && Strings.testRegexList(GlobalConfig.launcher.favouriteApps, root.modelData.id)
    readonly property bool favouriteByRegex: root.modelData && !((GlobalConfig.launcher.favouriteApps ?? []).includes(root.modelData.id)) && root.isFavourite
    readonly property bool simple: Config.launcher.browseLayout === LauncherBrowseLayout.Simple
    readonly property int nameMode: Config.launcher.nameOverflow
    readonly property bool dragging: root.reorderable && (root.browser?.dragFromIndex ?? -1) === root.index
    readonly property bool dropTarget: root.reorderable && (root.browser?.reordering ?? false) && (root.browser?.dragToIndex ?? -1) === root.index && !root.dragging

    readonly property bool nameOverflows: nameMetrics.advanceWidth > name.width
    readonly property bool hovered: tileArea.containsMouse && !favArea.containsMouse && root.nameOverflows
    readonly property bool flipped: root.hovered && root.nameMode === LauncherNameOverflow.Flip
    readonly property bool shrunk: root.hovered && root.nameMode === LauncherNameOverflow.Shrink
    readonly property bool labelTruncated: root.flipped ? (flipFace.item?.truncated ?? false) : name.truncated
    readonly property int maxNameLines: nameMetrics.height > 0 ? Math.max(1, Math.floor((root.implicitHeight - Tokens.spacing.small) / nameMetrics.height)) : 1
    readonly property int labelLines: root.shrunk ? 3 : 2
    readonly property int lineHeight: Math.max(1, Math.round(nameMetrics.height))
    readonly property int labelHeight: root.lineHeight * root.labelLines
    readonly property int baseIconSize: Math.min(Math.round(root.implicitWidth * 0.5), Math.max(16, root.implicitHeight - root.labelHeight - Tokens.spacing.extraSmall * 2))

    implicitWidth: Tokens.sizes.launcher.browseTileWidth
    implicitHeight: Tokens.sizes.launcher.browseTileHeight

    scale: root.dragging ? 1.06 : 1
    z: root.dragging ? 2 : 0
    opacity: root.dragging ? 0.92 : 1

    Behavior on scale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    TextMetrics {
        id: nameMetrics

        font: name.font
        text: name.text
    }

    StyledRect {
        anchors.fill: parent
        anchors.margins: Tokens.spacing.extraSmall
        radius: Tokens.rounding.large
        color: Colours.palette.m3primary
        opacity: root.dropTarget ? 0.24 : root.selected ? 0.14 : 0

        Behavior on opacity {
            Anim {
                type: Anim.StandardSmall
            }
        }
    }

    StateLayer {
        id: tileArea

        anchors.fill: parent
        radius: Tokens.rounding.large
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        // A press that turns into a drag rearranges the pinned grid; the grid must
        // not take the drag as a flick before the tile has seen it.
        preventStealing: root.reorderable
        onContainsMouseChanged: {
            if (containsMouse)
                root.browser.selectTile(root.index);
        }
        onClicked: mouse => {
            if (root.browser?.justReordered)
                return;
            if (mouse.button === Qt.RightButton) {
                root.browser.openContextMenu(root.modelData, root);
            } else {
                root.browser.launch(root.modelData);
            }
        }
        onPositionChanged: event => {
            if (!root.reorderable || !pressed)
                return;
            if (!root.browser.reordering) {
                if (Math.hypot(event.x - pressX, event.y - pressY) < Config.launcher.dragThreshold)
                    return;
                root.browser.beginReorder(root.index);
            }
            root.browser.updateReorder(root.mapToItem(root.browser.gridItem, event.x, event.y));
        }
        onReleased: root.browser.endReorder()

        ToolTip.visible: tileArea.containsMouse && !favArea.containsMouse && root.labelTruncated
        ToolTip.text: root.modelData?.name ?? ""
    }

    Item {
        id: page

        anchors.fill: parent
        clip: true

        Item {
            id: track

            width: page.width
            height: page.height * 2
            y: root.flipped ? -page.height : 0

            Behavior on y {
                Anim {
                    type: Anim.FastSpatial
                }
            }

            Column {
                id: content

                anchors.horizontalCenter: parent.horizontalCenter
                y: Tokens.spacing.extraSmall
                spacing: Tokens.spacing.extraSmall

                Item {
                    id: iconBox

                    anchors.horizontalCenter: parent.horizontalCenter

                    implicitWidth: root.baseIconSize
                    implicitHeight: root.shrunk ? Math.round(root.baseIconSize / 2) : root.baseIconSize

                    Behavior on implicitHeight {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    IconImage {
                        id: icon

                        anchors.centerIn: parent
                        asynchronous: true
                        source: WinIcons.sourceFor(root.modelData, "", root.modelData?.id ?? "", 0)
                        implicitSize: root.baseIconSize
                        scale: iconBox.height / root.baseIconSize
                    }
                }

                Item {
                    id: nameBox

                    anchors.horizontalCenter: parent.horizontalCenter
                    clip: true
                    implicitWidth: root.implicitWidth

                    implicitHeight: root.labelHeight

                    NameLabel {
                        id: name

                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                        maxLines: root.labelLines
                    }
                }
            }

            Loader {
                id: flipFace

                active: root.nameMode === LauncherNameOverflow.Flip
                anchors.horizontalCenter: parent.horizontalCenter
                y: page.height + (page.height - height) / 2
                sourceComponent: Component {
                    NameLabel {
                        maxLines: root.maxNameLines
                    }
                }
            }
        }
    }

    MaterialIcon {
        id: favIcon

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Tokens.spacing.extraSmall
        anchors.rightMargin: Tokens.spacing.extraSmall

        width: 22
        height: 22
        fontStyle: Tokens.font.icon.small

        opacity: ((root.simple ? tileArea.containsMouse : root.isFavourite) || favArea.containsMouse) ? 1 : 0
        text: root.isFavourite ? "favorite" : "favorite_border"
        fill: root.isFavourite ? 1 : 0
        color: root.favouriteByRegex ? Colours.palette.m3outline : (root.isFavourite ? Colours.palette.m3primary : (favArea.containsMouse ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant))

        Behavior on color {
            CAnim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.StandardSmall
            }
        }

        StateLayer {
            id: favArea

            anchors.fill: undefined
            anchors.centerIn: parent
            implicitWidth: 26
            implicitHeight: 26
            radius: Tokens.rounding.full
            cursorShape: root.favouriteByRegex ? Qt.ArrowCursor : Qt.PointingHandCursor

            onClicked: {
                if (root.favouriteByRegex)
                    return;
                const appId = root.modelData?.id;
                if (!appId)
                    return;
                const favApps = GlobalConfig.launcher.favouriteApps ? [...GlobalConfig.launcher.favouriteApps] : [];
                if (Strings.testRegexList(favApps, appId)) {
                    const idx = favApps.indexOf(appId);
                    if (idx !== -1)
                        favApps.splice(idx, 1);
                } else {
                    favApps.push(appId);
                }
                GlobalConfig.launcher.favouriteApps = favApps;
                root.browser.refresh();
            }

            ToolTip.visible: favArea.containsMouse && root.favouriteByRegex
            ToolTip.text: qsTr("Pinned by a pattern in your favorites")
        }
    }

    component NameLabel: StyledText {
        required property int maxLines

        text: root.modelData?.name ?? ""
        color: root.selected ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
        font: root.simple ? Tokens.font.label.builders.medium.size(9).build() : Tokens.font.label.medium
        elide: Text.ElideRight
        wrapMode: Text.Wrap
        maximumLineCount: maxLines
        width: Math.max(0, root.width - Tokens.padding.extraSmall * 2)
        horizontalAlignment: Text.AlignHCenter
    }
}
