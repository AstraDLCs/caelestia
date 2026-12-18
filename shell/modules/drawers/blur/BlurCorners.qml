import QtQuick
import Quickshell
import Caelestia.Config

Region {
    required property string vAnchor
    required property string hAnchor
    required property int blurQuality
    required property real inLeft
    required property real inRight
    required property real inTop
    required property real inBottom
    required property real rTop
    required property real rBottom
    required property real rLeft
    required property real rRight

    readonly property bool masked: GlobalConfig.appearance.blurMask
    readonly property real rTL: Math.min(rTop, rLeft)
    readonly property real rTR: Math.min(rTop, rRight)
    readonly property real rBL: Math.min(rBottom, rLeft)
    readonly property real rBR: Math.min(rBottom, rRight)

    readonly property real bx: inLeft - rLeft
    readonly property real by: inTop - rTop
    readonly property real bw: inRight + rRight - bx
    readonly property real bh: inBottom + rBottom - by

    x: masked ? bx : 0
    y: masked ? by : 0
    width: masked ? bw : 0
    height: masked ? bh : 0
    topLeftRadius: (masked && rTL >= 1) ? rTL : 0
    topRightRadius: (masked && rTR >= 1) ? rTR : 0
    bottomLeftRadius: (masked && rBL >= 1) ? rBL : 0
    bottomRightRadius: (masked && rBR >= 1) ? rBR : 0
}