pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

StyledRect {
    id: root

    required property var popouts

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness

    implicitWidth: isHorizontal ? contentLayout.implicitWidth + Tokens.padding.medium * 2 : root.barThickness
    implicitHeight: isHorizontal ? root.barThickness : contentLayout.implicitHeight + Tokens.padding.medium * 2

    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, 0)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full

    visible: enabled && Weather.temp !== ""

    Component.onCompleted: Weather.reload()

    RowLayout {
        id: contentLayout

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            text: Weather.icon
            color: Colours.palette.m3secondary
            fontStyle: Tokens.font.icon.builders.medium.build()
        }

        StyledText {
            visible: root.isHorizontal
            text: Weather.temp
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurface
        }
    }

    PopoutMouseArea {
        target: root
        popouts: root.popouts
        isHorizontal: root.isHorizontal
        popoutName: "weather"
        contextName: "weathercontext"
    }
}
