import Quickshell.Services.UPower
import qs.components
import qs.services
import qs.utils

PerfStat {
    icon: UPower.displayDevice.isLaptopBattery ? Icons.getBatteryIcon(UPower.displayDevice.percentage, PowerState.charging) : "battery_unknown"
    accent: PowerState.onBattery && UPower.displayDevice.percentage <= 0.2 ? Colours.palette.m3error : Colours.palette.m3primary
    value: UPower.displayDevice.percentage
    valueText: UPower.displayDevice.isLaptopBattery ? Math.round(UPower.displayDevice.percentage * 100) : qsTr("N/A")
}
