pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config

Region {
    id: root

    required property string vAnchor
    required property string hAnchor
    required property real bX
    required property real bY
    required property real bW
    required property real bH
    property real ir
    property real clipLeft: -1e9
    property real clipRight: 1e9
    property real clipTop: -1e9
    property real clipBottom: 1e9

    readonly property bool masked: GlobalConfig.appearance.blurMask && ir >= 1
    readonly property bool hasTopLeft: masked && (vAnchor === "top" || vAnchor === "both") && hAnchor !== "left" && hAnchor !== "both" && Math.floor(bX - ir) >= clipLeft
    readonly property bool hasTopRight: masked && (vAnchor === "top" || vAnchor === "both") && hAnchor !== "right" && hAnchor !== "both" && Math.ceil(right + ir) <= clipRight
    readonly property bool hasBottomLeft: masked && (vAnchor === "bottom" || vAnchor === "both") && hAnchor !== "left" && hAnchor !== "both" && Math.floor(bX - ir) >= clipLeft
    readonly property bool hasBottomRight: masked && (vAnchor === "bottom" || vAnchor === "both") && hAnchor !== "right" && hAnchor !== "both" && Math.ceil(right + ir) <= clipRight
    readonly property bool hasLeftTop: masked && (hAnchor === "left" || hAnchor === "both") && vAnchor !== "top" && vAnchor !== "both" && Math.floor(bY - ir) >= clipTop
    readonly property bool hasLeftBottom: masked && (hAnchor === "left" || hAnchor === "both") && vAnchor !== "bottom" && vAnchor !== "both" && Math.ceil(bottom + ir) <= clipBottom
    readonly property bool hasRightTop: masked && (hAnchor === "right" || hAnchor === "both") && vAnchor !== "top" && vAnchor !== "both" && Math.floor(bY - ir) >= clipTop
    readonly property bool hasRightBottom: masked && (hAnchor === "right" || hAnchor === "both") && vAnchor !== "bottom" && vAnchor !== "both" && Math.ceil(bottom + ir) <= clipBottom

    readonly property real bottom: bY + bH
    readonly property real right: bX + bW
    readonly property real outer: Math.ceil(ir)
    readonly property real span: Math.ceil(ir * 2)

    // Each fillet is an integer-snapped box with the quarter-circle cut out by a
    // native ellipse. One Region per corner replaces the old strip fan.
    BlurFillet {
        active: root.hasTopLeft
        boxX: Math.floor(root.bX - root.ir)
        boxY: root.bY
        boxWidth: root.bX - Math.floor(root.bX - root.ir)
        boxHeight: root.outer
        ellipseX: Math.floor(root.bX - root.ir * 2)
        ellipseY: root.bY
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasTopRight
        boxX: root.right
        boxY: root.bY
        boxWidth: root.outer
        boxHeight: root.outer
        ellipseX: Math.floor(root.right)
        ellipseY: root.bY
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasBottomLeft
        boxX: Math.floor(root.bX - root.ir)
        boxY: Math.floor(root.bottom - root.ir)
        boxWidth: root.bX - Math.floor(root.bX - root.ir)
        boxHeight: root.bottom - Math.floor(root.bottom - root.ir)
        ellipseX: Math.floor(root.bX - root.ir * 2)
        ellipseY: Math.floor(root.bottom - root.ir * 2)
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasBottomRight
        boxX: root.right
        boxY: Math.floor(root.bottom - root.ir)
        boxWidth: root.outer
        boxHeight: root.bottom - Math.floor(root.bottom - root.ir)
        ellipseX: Math.floor(root.right)
        ellipseY: Math.floor(root.bottom - root.ir * 2)
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasLeftTop
        boxX: root.bX
        boxY: Math.floor(root.bY - root.ir)
        boxWidth: root.outer
        boxHeight: root.bY - Math.floor(root.bY - root.ir)
        ellipseX: Math.floor(root.bX)
        ellipseY: Math.floor(root.bY - root.ir * 2)
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasLeftBottom
        boxX: root.bX
        boxY: root.bottom
        boxWidth: root.outer
        boxHeight: root.outer
        ellipseX: Math.floor(root.bX)
        ellipseY: root.bottom
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasRightTop
        boxX: Math.floor(root.right - root.ir)
        boxY: Math.floor(root.bY - root.ir)
        boxWidth: root.right - Math.floor(root.right - root.ir)
        boxHeight: root.bY - Math.floor(root.bY - root.ir)
        ellipseX: Math.floor(root.right - root.ir * 2)
        ellipseY: Math.floor(root.bY - root.ir * 2)
        ellipseSize: root.span
    }

    BlurFillet {
        active: root.hasRightBottom
        boxX: Math.floor(root.right - root.ir)
        boxY: root.bottom
        boxWidth: root.right - Math.floor(root.right - root.ir)
        boxHeight: root.outer
        ellipseX: Math.floor(root.right - root.ir * 2)
        ellipseY: root.bottom
        ellipseSize: root.span
    }
}
