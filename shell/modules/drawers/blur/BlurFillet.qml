import QtQuick
import Quickshell

Region {
    id: root

    required property bool active
    required property real boxX
    required property real boxY
    required property real boxWidth
    required property real boxHeight
    required property real ellipseX
    required property real ellipseY
    required property real ellipseSize

    x: active ? boxX : 0
    y: active ? boxY : 0
    width: active ? boxWidth : 0
    height: active ? boxHeight : 0

    Region {
        x: root.active ? root.ellipseX : 0
        y: root.active ? root.ellipseY : 0
        width: root.active ? root.ellipseSize : 0
        height: root.active ? root.ellipseSize : 0
        shape: RegionShape.Ellipse
        intersection: Intersection.Subtract
    }
}
