pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root

    required property var entry
    property var bar: null
    property var popouts: null
    property bool ownHover: true

    readonly property var child: inner.count > 0 ? inner.itemAt(0) : null

    implicitWidth: root.child ? root.child.implicitWidth : 0
    implicitHeight: root.child ? root.child.implicitHeight : 0

    Repeater {
        id: inner

        model: root.entry ? [root.entry] : []

        delegate: BarWidgetDelegate {
            bar: root.bar
            popouts: root.popouts
            ownHover: root.ownHover
        }
    }
}
