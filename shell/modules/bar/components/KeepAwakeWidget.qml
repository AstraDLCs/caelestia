pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services

BarIcon {
    id: root

    readonly property bool awake: IdleInhibitor.enabled

    entryId: "keepawake"
    draggable: true

    visible: enabled && (!Config.bar.keepawake.autoHide || root.awake)
    tooltip: root.awake ? `${qsTr("Keep awake")} (${IdleInhibitor.periodText})` : qsTr("Keep awake")

    glyphComponent: Component {
        MaterialIcon {
            text: "coffee"
            fill: root.awake ? 1 : 0
            fontScale: root.iconScale
            color: root.awake ? Colours.palette.m3primary : Colours.palette.m3secondary
        }
    }

    onActivated: IdleInhibitor.setEnabled(!IdleInhibitor.enabled)
    onContextMenuRequested: root.openPopout("keepawakemenu")
}
