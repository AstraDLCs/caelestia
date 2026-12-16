pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property string entryId
    required property Component glyphComponent
    property var popouts
    property bool draggable: false
    property string dragKind: "widget"
    property string dragKey: ""
    property string tooltip: ""
    property string accessibleName: ""
    property string accessibleDescription: ""
    // A tray capsule draws its hover the way the dock capsule does: a quiet wash
    // under a button that fills the capsule's inset button tile.
    property bool capsuleHover: false
    property real hoverSize: 0
    property bool ownHover: true
    property bool showPressRipple: true
    // The release that ends a drag lands on the icon the drag started from, which Qt
    // reports as a click. It is not one: it is the end of the gesture.
    property bool suppressClick: false
    property bool insidePopout: false

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property real rawScale: !isNaN(Config.bar.scale) ? Config.bar.scale : 1.0
    readonly property real barScale: root.rawScale < 1.0 ? Math.sqrt(Math.max(0.1, root.rawScale)) : root.rawScale
    readonly property int barThickness: Math.round(Tokens.sizes.bar.innerWidth * root.barScale)
    readonly property real iconScale: 1.2 * root.barScale
    readonly property bool dragging: dragGesture.active
    readonly property bool hovered: area.containsMouse && (root.insidePopout || !(root.popouts?.blocksHoverNames ?? false))
    readonly property Item glyph: glyphLoader.item
    readonly property real glyphWidth: glyphLoader.implicitWidth
    readonly property real glyphHeight: glyphLoader.implicitHeight
    readonly property real glyphSize: Math.max(glyphLoader.implicitWidth, glyphLoader.implicitHeight)
    readonly property real hoverExtent: root.hoverSize > 0 ? root.hoverSize : root.glyphSize

    signal activated()
    signal middleActivated()
    signal contextMenuRequested()

    function openPopout(name: string): void {
        const popouts = root.popouts;
        if (!popouts)
            return;

        if (popouts.hasCurrent && popouts.currentName === name) {
            popouts.hasCurrent = false;
            return;
        }

        popouts.currentName = name;
        popouts.currentCenter = root.isHorizontal ? root.mapToItem(null, root.width / 2, 0).x : root.mapToItem(null, 0, root.height / 2).y;
        popouts.hasCurrent = true;
    }

    implicitWidth: root.isHorizontal ? Math.round(glyphLoader.implicitWidth) : root.barThickness
    implicitHeight: root.isHorizontal ? root.barThickness : Math.round(glyphLoader.implicitHeight)
    opacity: root.dragging && TrayDrag.ghost !== null ? 0.35 : 1

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    TrayDragGesture {
        id: dragGesture

        kind: root.dragKind
        key: root.dragKey
        widgetId: root.entryId
        enabled: root.draggable
        ghostSource: glyphLoader

        onDropped: root.suppressClick = true
    }

    StyledRect {
        anchors.centerIn: parent
        width: root.hoverExtent
        height: root.hoverExtent
        radius: root.capsuleHover ? Tokens.rounding.full : (Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full)
        color: root.capsuleHover ? Colours.palette.m3onSurface : Colours.tPalette.m3surfaceContainer
        opacity: root.capsuleHover ? (area.containsMouse ? 0.12 : 0) : (root.ownHover && area.containsMouse ? 0.9 : 0)

        Behavior on opacity {
            Anim {
                type: root.capsuleHover ? Anim.DefaultEffects : Anim.DefaultSpatial
            }
        }
    }

    Loader {
        id: glyphLoader

        anchors.centerIn: parent
        sourceComponent: root.glyphComponent
    }

    StateLayer {
        id: area

        anchors.fill: parent
        radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
        showHoverBackground: false
        showPressRipple: root.showPressRipple
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: root.accessibleName.length > 0 ? root.accessibleName : root.tooltip
        Accessible.description: root.accessibleDescription

        onClicked: mouse => {
            if (root.suppressClick) {
                root.suppressClick = false;
                return;
            }
            if (mouse.button === Qt.MiddleButton)
                root.middleActivated();
            else if (mouse.button === Qt.RightButton)
                root.contextMenuRequested();
            else
                root.activated();
        }
    }

    Connections {
        function onPressedChanged(): void {
            if (area.pressed)
                root.suppressClick = false;
        }

        target: area
    }

    Loader {
        asynchronous: true
        active: root.tooltip.length > 0 && !root.insidePopout
        z: 10000
        width: 0
        height: 0

        sourceComponent: Component {
            Tooltip {
                parent: root.Window.contentItem
                target: root
                text: root.tooltip
            }
        }
    }
}
