import QtQuick
import Quickshell

Region {
    id: root

    required property real inLeft
    required property real inRight
    required property real inTop
    required property real inBottom
    required property real rTop
    required property real rBottom
    required property real rLeft
    required property real rRight
    property bool active: true

    readonly property real rTL: Math.min(rTop, rLeft)
    readonly property real rTR: Math.min(rTop, rRight)
    readonly property real rBL: Math.min(rBottom, rLeft)
    readonly property real rBR: Math.min(rBottom, rRight)
    readonly property real bx: inLeft - rLeft
    readonly property real by: inTop - rTop
    readonly property real bw: inRight + rRight - bx
    readonly property real bh: inBottom + rBottom - by

    x: active ? bx : 0
    y: active ? by : 0
    width: active ? bw : 0
    height: active ? bh : 0
    topLeftRadius: (active && rTL >= 1) ? rTL : 0
    topRightRadius: (active && rTR >= 1) ? rTR : 0
    bottomLeftRadius: (active && rBL >= 1) ? rBL : 0
    bottomRightRadius: (active && rBR >= 1) ? rBR : 0
}
