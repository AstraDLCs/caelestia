pragma ComponentBehavior: Bound

import QtQuick.Layouts
import qs.components.controls
import qs.utils
import qs.modules.bar
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Dock")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Enable component")
                checked: BarPlacements.placementOf("dock") !== "off"
                reset: ({
                    customGet: () => BarPlacements.placementOf("dock") !== "off",
                    customDef: true,
                    customSet: v => BarPlacements.setShown("dock", v)
                })
                onToggled: BarPlacements.setShown("dock", checked)
            }

            RelatedRow {
                nState: root.nState
                pageKey: "dockPanel"
                subPage: "dockPanel"
                icon: "dock_to_bottom"
                label: qsTr("Dock settings")
                status: qsTr("Configure dock panel, bar dock, and shared options")
            }
        }
    }
}
