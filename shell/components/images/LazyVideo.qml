pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root

    property bool active: false
    property bool paused: false
    property url source
    property int fillMode: Image.PreserveAspectFit
    property real playbackRate: 1.0
    readonly property bool playing: loader.item?.playing ?? false

    visible: root.active

    Loader {
        id: loader

        anchors.fill: parent
        active: root.active
        asynchronous: true
        source: root.active ? Qt.resolvedUrl("LoopingVideo.qml") : ""

        Binding {
            when: loader.status === Loader.Ready
            target: loader.item
            property: "source"
            value: root.source
        }

        Binding {
            when: loader.status === Loader.Ready
            target: loader.item
            property: "fillMode"
            value: root.fillMode
        }

        Binding {
            when: loader.status === Loader.Ready
            target: loader.item
            property: "playbackRate"
            value: root.playbackRate
        }

        Binding {
            when: loader.status === Loader.Ready
            target: loader.item
            property: "paused"
            value: root.paused
        }
    }
}
