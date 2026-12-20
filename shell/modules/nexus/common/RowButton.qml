pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

SettingsRow {
    id: root

    property alias text: root.label
    property string trailingIcon

    function activate(): void {
        if (root.enabled)
            root.clicked(null);
    }

    rowClickable: root.enabled
    rowActivatable: root.enabled

    MaterialIcon {
        visible: root.trailingIcon.length > 0
        text: root.trailingIcon
        color: Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.medium
    }
}
