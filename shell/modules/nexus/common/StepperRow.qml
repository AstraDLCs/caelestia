pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

SettingsRow {
    id: root

    property real value
    property real from: 0
    property real to: 99
    property real stepSize: 1

    readonly property alias spinBox: spinBox

    signal moved(value: real)

    function decimals(): int {
        return root.stepSize < 1 ? Math.max(1, Math.ceil(-Math.log10(root.stepSize))) : 0;
    }

    function round(v: real): real {
        const d = root.decimals();
        return Math.round(v * Math.pow(10, d)) / Math.pow(10, d);
    }

    function stepLeft(): void {
        const v = root.round(Math.max(root.from, root.value - root.stepSize));
        if (v !== root.value)
            root.moved(v);
    }

    function stepRight(): void {
        const v = root.round(Math.min(root.to, root.value + root.stepSize));
        if (v !== root.value)
            root.moved(v);
    }

    CustomMouseArea {
        function onWheel(event: WheelEvent) {
            if (event.angleDelta.y > 0)
                root.stepRight();
            else if (event.angleDelta.y < 0)
                root.stepLeft();
        }

        acceptedButtons: Qt.NoButton

        implicitWidth: spinBox.implicitWidth
        implicitHeight: spinBox.implicitHeight

        CustomSpinBox {
            id: spinBox

            anchors.fill: parent

            min: root.from
            max: root.to
            step: root.stepSize
            value: root.value
            onValueModified: v => root.moved(v)
        }
    }
}
