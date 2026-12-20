pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

NexusDialog {
    id: root

    readonly property string url: urlField.text

    function openDialog(): void {
        PluginStore.installError = "";
        root.open();
    }

    title: qsTr("Install from URL")
    message: qsTr("A plugin runs inside the shell with the same access as this session. The repository root must contain metadata.json.")
    confirmText: PluginStore.installing ? qsTr("Installing…") : qsTr("Install")
    confirmDisabled: PluginStore.installing || root.url === ""
    closeOnConfirm: false
    dismissible: !PluginStore.installing

    onConfirmed: PluginStore.installFromUrl(root.url)

    Connections {
        function onInstallingChanged(): void {
            if (!PluginStore.installing && PluginStore.installError === "")
                root.close();
        }

        target: PluginStore
    }

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Git URL")
        font: Tokens.font.label.medium
        color: Colours.palette.m3onSurfaceVariant
    }

    StyledTextField {
        id: urlField

        Layout.fillWidth: true
        placeholderText: "https://…"
    }

    StyledText {
        Layout.fillWidth: true
        visible: PluginStore.installError !== ""
        text: PluginStore.installError
        font: Tokens.font.label.small
        color: Colours.palette.m3error
        wrapMode: Text.Wrap
    }
}
