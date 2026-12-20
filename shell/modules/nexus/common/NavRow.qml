pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

SettingsRow {
    id: root

    // Written by call sites as the supporting line rather than a trailing
    // readout, because a destination's second line explains it.
    property alias status: root.subtext

    property string pageKey: ""
    property int pageIdx: -1
    property bool isCurrent: false

    function activate(): void {
        root.clicked(null);
    }

    rowClickable: true
    rowActivatable: true
    color: root.isSelected ? Colours.layer(Colours.palette.m3surfaceContainerHigh, 4) : root.isCurrent ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
    iconColour: root.isCurrent ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant

    MaterialIcon {
        text: "chevron_right"
        color: root.isCurrent ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.medium
    }
}
