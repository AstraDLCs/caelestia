pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus

BarIcon {
    id: root

    readonly property var status: UpdateStatus.describe(null, false)

    entryId: "updateIndicator"
    draggable: true
    tooltip: root.status.title
    accessibleName: qsTr("Caelestia updates: %1").arg(root.status.title)
    accessibleDescription: qsTr("Left-click to open the Updates page. Right-click for the icon's menu, where updates can be checked now")

    glyphComponent: MaterialIcon {
        text: root.status.icon
        fontScale: root.iconScale
        color: root.status.danger ? Colours.palette.m3error : root.status.highlight ? Colours.palette.m3primary : Colours.palette.m3secondary

        StyledRect {
            visible: root.status.attention === true
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: -Tokens.padding.extraSmall
            anchors.topMargin: -Tokens.padding.extraSmall
            implicitWidth: Tokens.padding.extraSmall * 2
            implicitHeight: implicitWidth
            radius: Tokens.rounding.full
            color: root.status.danger ? Colours.palette.m3error : Colours.palette.m3primary
        }
    }

    onActivated: WindowFactory.create(null, { initialPageIdx: "updates", initialSubPage: "updates" })
    onContextMenuRequested: root.openPopout("updateIndicator")
}
