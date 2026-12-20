import QtQuick

ClipRect {
    id: root

    property alias border: borderRect.border

    color: "transparent"

    Rectangle {
        id: borderRect

        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        z: 1
    }
}
