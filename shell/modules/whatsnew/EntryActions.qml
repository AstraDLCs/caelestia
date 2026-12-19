pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls

Flow {
    id: root

    property var entry: null
    property bool prominent: false
    readonly property bool hasSettings: root.entry ? root.entry.settingsPage !== undefined && root.entry.settingsPage !== null && root.entry.settingsPage !== "" : false
    readonly property bool hasUrl: root.entry ? root.entry.url !== undefined && root.entry.url !== null && root.entry.url !== "" : false

    signal openSettings()
    signal openUrl()

    Layout.fillWidth: true
    visible: root.hasSettings || root.hasUrl
    spacing: Tokens.spacing.extraSmall

    IconTextButton {
        visible: root.hasSettings
        text: qsTr("Open in Settings")
        icon: "settings"
        type: root.prominent ? TextButton.Filled : TextButton.Text
        font: Tokens.font.label.large
        horizontalPadding: root.prominent ? Tokens.padding.large : Tokens.padding.small
        verticalPadding: Tokens.padding.medium
        onClicked: root.openSettings()
    }

    IconTextButton {
        visible: root.hasUrl
        text: qsTr("Learn more")
        icon: "open_in_new"
        type: root.prominent && !root.hasSettings ? TextButton.Filled : TextButton.Text
        font: Tokens.font.label.large
        horizontalPadding: root.prominent ? (root.hasSettings ? Tokens.padding.medium : Tokens.padding.large) : Tokens.padding.small
        verticalPadding: Tokens.padding.medium
        onClicked: root.openUrl()
    }
}
