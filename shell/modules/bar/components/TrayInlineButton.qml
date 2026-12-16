pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// One button of the inline tray's overflow segment. The delegate is passed as a
// component value, not a static type, so the tray does not form a type cycle
// with the bar delegate that draws the tray itself.
Item {
    id: root

    required property var modelData
    property var delegateComponent: null
    property var bar: null
    property var popouts: null
    property real buttonSize: 0

    readonly property bool fixed: root.buttonSize > 0
    readonly property var child: inner.count > 0 ? inner.itemAt(0) : null

    function configureChild(): void {
        if (!root.child)
            return;
        if (root.fixed) {
            root.child.width = root.buttonSize;
            root.child.height = root.buttonSize;
        }
        const target = root.child.item;
        if (!target)
            return;
        if (root.fixed) {
            target.width = root.buttonSize;
            target.height = root.buttonSize;
        }
        if (target.hasOwnProperty("ownHover"))
            target.ownHover = false;
        if (target.hasOwnProperty("showPressRipple"))
            target.showPressRipple = false;
    }

    implicitWidth: root.fixed ? root.buttonSize : root.child ? root.child.implicitWidth : 0
    implicitHeight: root.fixed ? root.buttonSize : root.child ? root.child.implicitHeight : 0

    onChildChanged: root.configureChild()
    onButtonSizeChanged: root.configureChild()

    StyledRect {
        anchors.centerIn: parent
        width: root.buttonSize
        height: root.buttonSize
        radius: Tokens.rounding.full
        color: Colours.palette.m3onSurface
        opacity: extraHover.hovered ? 0.12 : 0

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    HoverHandler {
        id: extraHover
    }

    Binding {
        target: root.child
        property: "width"
        value: root.buttonSize
        when: root.fixed && root.child !== null
    }

    Binding {
        target: root.child
        property: "height"
        value: root.buttonSize
        when: root.fixed && root.child !== null
    }

    Binding {
        target: root.child ? root.child.item : null
        property: "width"
        value: root.buttonSize
        when: root.fixed && root.child !== null && root.child.item !== null
    }

    Binding {
        target: root.child ? root.child.item : null
        property: "height"
        value: root.buttonSize
        when: root.fixed && root.child !== null && root.child.item !== null
    }

    Binding {
        target: root.child ? root.child.item : null
        property: "ownHover"
        value: false
        when: root.child !== null && root.child.item !== null && root.child.item.hasOwnProperty("ownHover")
    }

    Binding {
        target: root.child ? root.child.item : null
        property: "showPressRipple"
        value: false
        when: root.child !== null && root.child.item !== null && root.child.item.hasOwnProperty("showPressRipple")
    }

    Item {
        id: content

        anchors.centerIn: parent
        width: root.fixed ? root.buttonSize : root.width
        height: root.fixed ? root.buttonSize : root.height

        Repeater {
            id: inner

            model: root.modelData ? [root.modelData] : []

            delegate: root.delegateComponent
        }
    }
}
