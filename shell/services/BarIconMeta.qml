pragma Singleton

import QtQuick

QtObject {
    id: root

    readonly property var statusIcons: ({
            lockStatus: { name: qsTr("Lock keys"), icon: "keyboard_capslock" },
            privacy: { name: qsTr("Privacy"), icon: "visibility_off" },
            kbLayout: { name: qsTr("Keyboard layout"), icon: "keyboard" },
            audio: { name: qsTr("Speakers"), icon: "volume_up" },
            microphone: { name: qsTr("Microphone"), icon: "mic" },
            network: { name: qsTr("Network"), icon: "wifi" },
            ethernet: { name: qsTr("Ethernet"), icon: "settings_ethernet" },
            bluetooth: { name: qsTr("Bluetooth"), icon: "bluetooth" },
            battery: { name: qsTr("Battery"), icon: "battery_full" },
            peripheralBattery: { name: qsTr("Device battery"), icon: "battery_5_bar" },
            nightlight: { name: qsTr("Night light"), icon: "bedtime" },
            notifications: { name: qsTr("Notifications"), icon: "notifications" },
            clipboard: { name: qsTr("Clipboard"), icon: "content_paste" }
        })

    readonly property var widgets: ({
            keepawake: { name: qsTr("Keep awake"), icon: "coffee" },
            updateIndicator: { name: qsTr("Updates"), icon: "update" },
            shellHealth: { name: qsTr("Shell health"), icon: "health_and_safety" }
        })

    function nameOf(id: string): string {
        return (root.statusIcons[id] ?? root.widgets[id] ?? { name: id }).name;
    }

    function iconOf(id: string): string {
        return (root.statusIcons[id] ?? root.widgets[id] ?? { icon: "widgets" }).icon;
    }
}
