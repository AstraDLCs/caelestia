import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls

IconButton {
    id: root

    property bool running
    property real fontScale: 1.0
    property real scaleOffset: 1.0

    type: IconButton.Filled
    font: Tokens.font.icon.builders.large.size(Tokens.font.icon.large.pointSize * root.fontScale).build()
    padding: Tokens.padding.large * root.scaleOffset
    isRound: !running
    defaultRadius: Tokens.rounding.large
    implicitWidth: implicitHeight * (running ? 1.4 : 1)
    label.animate: true

    Behavior on implicitWidth {
        Anim {
            type: Anim.FastSpatial
        }
    }
}
