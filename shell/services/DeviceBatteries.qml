pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Config

Singleton {
    id: root

    readonly property int grace: 120000
    readonly property var batteries: store.batteries

    function refresh(): void {
        const now = Date.now();
        const listed = UPower.devices.values.filter(d => root.isPeripheral(d));

        for (const device of listed) {
            if (device.percentage > 0)
                store.lastSeen[device.nativePath] = root.snapshotOf(device);
        }

        const gone = store.present.filter(prev => !listed.some(d => d.nativePath === prev.nativePath)).map(d => Object.assign(store.lastSeen[d.nativePath] ?? root.snapshotOf(d), {
            goneAt: now
        }));
        const kept = [];
        for (const entry of gone.concat(store.kept)) {
            if (now - entry.goneAt > root.grace)
                continue;
            const id = root.identityOf(entry);
            if (listed.some(d => root.identityOf(d) === id) || kept.some(k => root.identityOf(k) === id))
                continue;
            kept.push(entry);
        }

        store.present = listed;
        store.kept = kept;

        const next = listed.concat(kept);
        const same = store.batteries.length === next.length && next.every((d, i) => store.batteries[i].nativePath === d.nativePath && store.batteries[i].percentage === d.percentage && store.batteries[i].state === d.state);
        if (!same)
            store.batteries = next;
    }

    function snapshotOf(device: var): var {
        return {
            nativePath: device.nativePath,
            model: device.model,
            type: device.type,
            percentage: device.percentage,
            state: device.state
        };
    }

    function isPeripheral(device: var): bool {
        return !device.isLaptopBattery && device.type !== UPowerDeviceType.LinePower && device.isPresent && !(Config.bar.status.peripheralBatteryExcluded ?? []).some(e => e === device.model || e === device.nativePath); // qmllint disable unresolved-type
    }

    function identityOf(device: var): string {
        const model = device && device.model ? String(device.model) : "";
        const name = model.length > 0 ? model : String(device ? device.nativePath ?? "" : "").replace(/_\d+$/, "");
        return `${name}/${device ? device.type : ""}`;
    }

    function glyph(type: int): string {
        switch (type) {
        case UPowerDeviceType.Mouse:
        case UPowerDeviceType.Touchpad:
            return "mouse";
        case UPowerDeviceType.Keyboard:
            return "keyboard";
        case UPowerDeviceType.Headset:
        case UPowerDeviceType.Headphones:
            return "headphones";
        case UPowerDeviceType.GamingInput:
            return "sports_esports";
        case UPowerDeviceType.Pen:
            return "stylus";
        case UPowerDeviceType.Speakers:
        case UPowerDeviceType.OtherAudio:
            return "speaker";
        case UPowerDeviceType.Phone:
            return "smartphone";
        default:
            return "battery_full";
        }
    }

    QtObject {
        id: store

        property var batteries: []
        property var present: []
        property var kept: []
        property var lastSeen: ({})

        readonly property Timer sweep: Timer {
            interval: 5000
            running: true
            repeat: true

            onTriggered: root.refresh()

            Component.onCompleted: root.refresh()
        }
    }
}
