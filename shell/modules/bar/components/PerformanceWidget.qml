pragma ComponentBehavior: Bound

import QtQuick
import "performance"
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

StyledRect {
    id: root

    required property var popouts

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness
    readonly property string pill: String(Config.bar.performance?.pill ?? "").trim().toLowerCase()
    readonly property string widgetStyle: String(Config.bar.performance?.widgetStyle ?? "classic").trim().toLowerCase()
    readonly property bool widgetShowText: typeof Config.bar.performance !== "undefined" && Config.bar.performance.widgetShowText !== undefined ? Config.bar.performance.widgetShowText : true
    readonly property string effectivePill: root.pill === "" ? "cpu" : root.pill
    readonly property bool effectiveIcon: root.widgetStyle === "icon" || root.pill === ""
    readonly property string widgetPillStyle: root.widgetStyle === "compact" ? "compact" : "classic"

    readonly property var pillComponent: {
        switch (root.effectivePill) {
        case "cpu":
            return cpuPill;
        case "gpu":
            return gpuPill;
        case "memory":
            return memoryPill;
        case "storage":
            return storagePill;
        case "network":
            return networkPill;
        case "battery":
            return batteryPill;
        default:
            return null;
        }
    }

    implicitWidth: isHorizontal ? (root.effectiveIcon ? root.barThickness : Math.max(root.barThickness, pillLoader.implicitWidth)) : root.barThickness
    implicitHeight: isHorizontal ? root.barThickness : (root.effectiveIcon ? root.barThickness : Math.max(root.barThickness, pillLoader.implicitHeight))

    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, 0)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full

    visible: enabled

    Component.onCompleted: {
        if (root.pill === "" && root.widgetStyle === "classic") {
            GlobalConfig.bar.performance.pill = "cpu";
            GlobalConfig.bar.performance.widgetStyle = "icon";
            GlobalConfig.save();
        }
    }

    Loader {
        id: pillLoader

        anchors.centerIn: parent
        width: implicitWidth
        height: implicitHeight
        sourceComponent: root.effectiveIcon ? null : root.pillComponent
    }

    MaterialIcon {
        anchors.centerIn: parent
        text: "speed"
        color: Colours.palette.m3onSurface
        fontStyle: Tokens.font.icon.builders.medium.build()

        visible: root.effectiveIcon
    }

    Component {
        id: cpuPill

        PerfCpu {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    Component {
        id: gpuPill

        PerfGpu {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    Component {
        id: memoryPill

        PerfMemory {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    Component {
        id: storagePill

        PerfStorage {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    Component {
        id: networkPill

        PerfNetwork {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    Component {
        id: batteryPill

        PerfBattery {
            showText: root.widgetShowText
            pillStyle: root.widgetPillStyle
        }
    }

    PopoutMouseArea {
        id: contextArea

        target: root
        popouts: root.popouts
        isHorizontal: root.isHorizontal
        popoutName: "performance"
        contextName: "performancecontext"
    }
}
