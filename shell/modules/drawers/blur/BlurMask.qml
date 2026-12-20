import QtQuick
import Quickshell
import Caelestia.Config
import qs.utils

Region {
    id: root

    required property Item target
    required property Item contentItem
    property string vAnchor: (target && target["vAnchor"] !== undefined) ? target["vAnchor"] : "bottom"
    property string hAnchor: (target && target["hAnchor"] !== undefined) ? target["hAnchor"] : "right"
    property real offsetScale: (target && target["offsetScale"] !== undefined) ? target["offsetScale"] : 0

    property real blurOffsetTop: 0
    property real blurOffsetBottom: 0
    property real blurOffsetLeft: 0
    property real blurOffsetRight: 0
    property real tuckX: 0
    property real tuckY: 0
    property matrix4x4 deformMatrix
    property real radius: (target && target["radius"] !== undefined) ? target["radius"] : Surface.panelRounding
    property real invertedRadius: 0
    property real filletClipLeft: -1e9
    property real filletClipRight: 1e9
    property real filletClipTop: -1e9
    property real filletClipBottom: 1e9
    property bool live: true

    readonly property bool masked: GlobalConfig.appearance.blurMask
    readonly property bool active: root.offsets.isActive
    readonly property real rTL: Math.min(root.offsets.rTop, root.offsets.rLeft)
    readonly property real rTR: Math.min(root.offsets.rTop, root.offsets.rRight)
    readonly property real rBL: Math.min(root.offsets.rBottom, root.offsets.rLeft)
    readonly property real rBR: Math.min(root.offsets.rBottom, root.offsets.rRight)

    property BlurOffsets offsets: BlurOffsets {
        target: root.target
        live: root.live
        contentItem: root.contentItem
        vAnchor: root.vAnchor
        hAnchor: root.hAnchor
        offsetScale: root.offsetScale
        blurOffsetTop: root.blurOffsetTop
        blurOffsetBottom: root.blurOffsetBottom
        blurOffsetLeft: root.blurOffsetLeft
        blurOffsetRight: root.blurOffsetRight
        tuckX: root.tuckX
        tuckY: root.tuckY
        deformMatrix: root.deformMatrix
        radius: root.radius
        invertedRadius: root.invertedRadius
    }

    x: (root.masked && root.active) ? root.offsets.bX : 0
    y: (root.masked && root.active) ? root.offsets.bY : 0
    width: (root.masked && root.active) ? root.offsets.bW : 0
    height: (root.masked && root.active) ? root.offsets.bH : 0
    topLeftRadius: (root.masked && root.active && root.rTL >= 1) ? root.rTL : 0
    topRightRadius: (root.masked && root.active && root.rTR >= 1) ? root.rTR : 0
    bottomLeftRadius: (root.masked && root.active && root.rBL >= 1) ? root.rBL : 0
    bottomRightRadius: (root.masked && root.active && root.rBR >= 1) ? root.rBR : 0

    BlurInvertedCorners {
        vAnchor: root.vAnchor
        hAnchor: root.hAnchor
        bX: root.offsets.bX
        bY: root.offsets.bY
        bW: root.offsets.bW
        bH: root.offsets.bH
        ir: root.offsets.ir
        clipLeft: root.filletClipLeft
        clipRight: root.filletClipRight
        clipTop: root.filletClipTop
        clipBottom: root.filletClipBottom
    }

    Region {
        x: (!GlobalConfig.appearance.blurMask && root.offsets.isActive) ? (root.offsets.tX + root.offsets.deformOffsetX + root.offsets.tuckX) : 0
        y: (!GlobalConfig.appearance.blurMask && root.offsets.isActive) ? (root.offsets.tY + root.offsets.deformOffsetY + root.offsets.tuckY) : 0
        width: (!GlobalConfig.appearance.blurMask && root.offsets.isActive) ? (root.offsets.tW * root.offsets.tScale) : 0
        height: (!GlobalConfig.appearance.blurMask && root.offsets.isActive) ? (root.offsets.tH * root.offsets.tScale) : 0
    }
}
