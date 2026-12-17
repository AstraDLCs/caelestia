pragma ComponentBehavior: Bound

import QtQuick
import qs.components.controls
import qs.services
import qs.modules.bar

SplitButton {
    id: root

    required property string trayKey
    property bool allowForget: true

    readonly property string stateValue: TrayRegistry.stateOf(root.trayKey)

    type: SplitButton.Tonal
    active: menuItems.find(entry => entry.value === root.stateValue) ?? null
    fallbackText: TrayRegistry.stateLabel(root.stateValue)
    fallbackIcon: TrayRegistry.stateIcon(root.stateValue)
    Accessible.name: qsTr("Tray placement")

    menuItems: [
        MenuItem {
            text: TrayRegistry.stateLabel("visible")
            icon: TrayRegistry.stateIcon("visible")
            value: "visible"
        },
        MenuItem {
            text: TrayRegistry.stateLabel("collapsed")
            icon: TrayRegistry.stateIcon("collapsed")
            value: "collapsed"
        },
        MenuItem {
            text: TrayRegistry.stateLabel("hidden")
            icon: TrayRegistry.stateIcon("hidden")
            value: "hidden"
        },
        MenuItem {
            visible: root.allowForget && TrayRegistry.itemOf(root.trayKey) === null
            text: qsTr("Forget")
            icon: "delete"
            value: "forget"
        }
    ]

    menu.onItemSelected: item => {
        if (item.value === "forget")
            BarPlacements.forgetTrayIcon(root.trayKey);
        else
            BarPlacements.setTrayState(root.trayKey, item.value);
    }
}
