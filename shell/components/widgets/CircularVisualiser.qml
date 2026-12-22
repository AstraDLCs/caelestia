pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services

Item {
    id: root

    property bool active: true
    property int barCount: GlobalConfig.services.visualiserBars
    property var shape: null
    property real baseRadius: 0
    property real spacing: Tokens.spacing.medium
    property real maxMagnitude: 0
    property color barColor: Colours.palette.m3primary
    property real strokeWidth: 360 / Math.max(1, barCount) - Tokens.spacing.small / 4

    readonly property real centerX: width / 2
    readonly property real centerY: height / 2
    readonly property bool roundCaps: root.Tokens.rounding.scale !== 0
    readonly property var cavaValues: Audio.cava?.values ?? []

    ServiceRef {
        service: root.active ? Audio.cava : null
    }

    Repeater {
        model: root.visible ? Math.max(0, root.barCount) : 0

        Rectangle {
            id: bar

            required property int index

            readonly property real value: {
                const values = root.cavaValues;
                if (values.length === 0)
                    return 1e-2;
                const idx = Math.floor(index * values.length / Math.max(1, root.barCount));
                return Math.max(1e-2, Math.min(1, values[idx] ?? 0));
            }
            readonly property real angleDeg: index * 360 / Math.max(1, root.barCount)
            readonly property real innerDist: {
                if (root.shape) {
                    root.shape.rotation;
                    return root.shape.distanceAtAngle(angleDeg + 90) + root.spacing;
                }
                return root.baseRadius;
            }

            x: root.centerX + bar.innerDist
            y: root.centerY - root.strokeWidth / 2
            width: bar.value * root.maxMagnitude + root.strokeWidth
            height: root.strokeWidth
            radius: root.roundCaps ? height / 2 : 0
            color: root.barColor
            antialiasing: true
            transform: Rotation {
                origin.x: -bar.innerDist
                origin.y: root.strokeWidth / 2
                angle: bar.angleDeg
            }
        }
    }

    Behavior on barColor {
        CAnim {}
    }
}
