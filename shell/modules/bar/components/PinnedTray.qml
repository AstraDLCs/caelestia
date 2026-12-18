pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar

StyledRect {
    id: root

    property var popouts
    property bool inStatusPill: false

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"
    readonly property int barThickness: BarWidgets.barThickness
    readonly property bool showPill: !root.inStatusPill && Config.bar.tray.background
    readonly property int padding: root.showPill ? Tokens.padding.large : 0

    function widgetAt(barItem: var, x: real, y: real): var {
        const p = layout.mapFromItem(barItem, x, y);
        for (let i = 0; i < items.count; i++) {
            const child = items.itemAt(i);
            if (!child || !child.visible)
                continue;
            if (p.x >= child.x && p.x <= child.x + child.width && p.y >= child.y && p.y <= child.y + child.height)
                return child;
        }
        return null;
    }

    visible: items.count > 0
    implicitWidth: root.isHorizontal ? (items.count > 0 ? layout.implicitWidth + root.padding * 2 : 0) : root.barThickness
    implicitHeight: root.isHorizontal ? root.barThickness : (items.count > 0 ? layout.implicitHeight + root.padding * 2 : 0)
    color: Qt.alpha(Colours.tPalette.m3surfaceContainer, root.showPill && items.count > 0 ? Config.bar.widgetBackgroundOpacity : 0)
    radius: Config.bar.roundedWidgets ? Tokens.rounding.small : Tokens.rounding.full
    clip: true

    GridLayout {
        id: layout

        anchors.centerIn: parent

        columns: root.isHorizontal ? -1 : 1
        rows: root.isHorizontal ? 1 : -1
        flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
        columnSpacing: Tokens.spacing.small
        rowSpacing: Tokens.spacing.small

        Repeater {
            id: items

            model: ScriptModel {
                values: TrayRegistry.visibleItems
            }

            TrayItem {
                Layout.alignment: root.isHorizontal ? Qt.AlignVCenter : Qt.AlignHCenter
                popouts: root.popouts
                draggable: true
            }
        }
    }
}
