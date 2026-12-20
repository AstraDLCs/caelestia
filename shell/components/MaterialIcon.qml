import QtQuick
import Caelestia.Config
import qs.services

StyledText {
    property real fill
    property int grade: Colours.light ? 0 : -25
    property font fontStyle: Tokens.font.icon.small
    property real fontScale: 1

    swapFromScale: 0.25

    font: Tokens.font.icon.size(Math.round(fontStyle.pointSize * fontScale)).weight(fontStyle.weight).fill(fill.toFixed(1)).grade(grade).build()
}
