pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

Elevation {
    id: root

    property bool open: false
    property point target: Qt.point(0, 0)

    readonly property real edge: Tokens.padding.large
    readonly property alias layout: body

    default property alias content: body.data

    x: Math.max(root.edge, Math.min(root.parent.width - root.width - root.edge, root.target.x))
    y: Math.max(root.edge, Math.min(root.parent.height - root.height - root.edge, root.target.y))
    radius: Tokens.rounding.large
    level: 2
    opacity: root.open ? 1 : 0
    scale: root.open ? 1 : 0.9
    transformOrigin: Item.TopLeft

    Behavior on opacity {
        Anim {
            type: Anim.FastEffects
        }
    }

    Behavior on scale {
        Anim {
            type: Anim.FastSpatial
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
    }

    StyledRect {
        anchors.fill: parent
        radius: parent.radius
        color: GlobalConfig.appearance.pitchBlack ? "#000000" : Colours.palette.m3surfaceContainerLow

        ColumnLayout {
            id: body

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium
        }
    }
}
