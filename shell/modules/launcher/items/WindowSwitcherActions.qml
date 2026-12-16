pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components.controls
import qs.modules.launcher.services

Row {
    id: root

    required property var entry
    required property bool hovered
    required property bool selected
    required property real availableWidth
    required property real availableHeight

    readonly property string policy: GlobalConfig.tabSwitch.controlsVisibility
    readonly property int preferredSize: Math.max(26, Math.round(Tokens.font.icon.medium.pointSize * 2))
    readonly property int buttonSize: Math.max(24, Math.floor(Math.min(preferredSize, availableHeight, (availableWidth - spacing * 2) / 3)))
    readonly property font glyphFont: Tokens.font.icon.size(Math.min(Tokens.font.icon.medium.pointSize, Math.floor(buttonSize / 2))).build()

    spacing: Tokens.spacing.extraSmall
    visible: entry.windowCount === 1 && (policy === "always" || (policy === "hover" && hovered) || (policy === "selected" && selected))

    IconButton {
        width: root.buttonSize
        height: root.buttonSize
        type: IconButton.Tonal
        font: root.glyphFont
        icon: root.entry.minimized ? "open_in_new" : "minimize"
        accessibleName: root.entry.minimized ? qsTr("Restore window") : qsTr("Minimize window")
        onClicked: Windows.perform("minimize", root.entry.key)
    }

    IconButton {
        width: root.buttonSize
        height: root.buttonSize
        type: IconButton.Tonal
        font: root.glyphFont
        icon: root.entry.fullscreen ? "fullscreen_exit" : "fullscreen"
        accessibleName: root.entry.fullscreen ? qsTr("Exit fullscreen") : qsTr("Enter fullscreen")
        onClicked: Windows.perform("fullscreen", root.entry.key)
    }

    IconButton {
        width: root.buttonSize
        height: root.buttonSize
        type: IconButton.Tonal
        font: root.glyphFont
        icon: "close"
        accessibleName: qsTr("Close window")
        onClicked: Windows.perform("close", root.entry.key)
    }
}
