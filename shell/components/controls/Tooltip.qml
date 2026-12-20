import QtQuick
import QtQuick.Controls
import Quickshell
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

Popup {
    id: root

    required property Item target
    required property string text
    property int delay: 500
    property int timeout: 0

    readonly property string screenName: {
        if (root.target) {
            const name = (root.target.QsWindow.window as QsWindow)?.screen?.name;
            if (name)
                return name;
        }
        return Screens.activeScreen?.name ?? Screens.screens[0]?.name ?? "";
    }
    Config.screen: root.screenName
    Tokens.screen: root.screenName

    property real _maxContentWidth: 360
    property bool tooltipVisible: false
    property Timer showTimer: Timer {
        interval: root.delay
        onTriggered: root.tooltipVisible = true
    }
    property Timer hideTimer: Timer {
        interval: root.timeout
        onTriggered: root.tooltipVisible = false
    }

    function _updateMaxContentWidth(): void {
        if (!Tokens.screen) {
            root._maxContentWidth = 360;
            return;
        }
        const parentWidth = root.parent ? root.parent.width : 0;
        if (parentWidth <= 0) {
            root._maxContentWidth = 360;
            return;
        }
        const padding = Tokens.padding.medium;
        root._maxContentWidth = Math.max(padding, Math.min(parentWidth - padding * 4, 360));
    }

    function updatePosition() {
        if (!target || !parent || !Tokens.screen)
            return;

        Qt.callLater(() => {
            if (!target || !parent || !tooltipRect)
                return;

            const targetPos = target.mapToItem(parent, 0, 0);
            const targetCenterX = targetPos.x + target.width / 2;

            // Get tooltip size (use width/height if available, otherwise implicit)
            const tooltipWidth = tooltipRect.width > 0 ? tooltipRect.width : tooltipRect.implicitWidth;
            const tooltipHeight = tooltipRect.height > 0 ? tooltipRect.height : tooltipRect.implicitHeight;

            let newX = targetCenterX - tooltipWidth / 2;

            let newY = targetPos.y - tooltipHeight - Tokens.spacing.small;

            const padding = Tokens.padding.medium;
            newX = CUtils.clamp(newX, padding, parent.width - tooltipWidth - padding);
            if (newY < padding) {
                newY = CUtils.clamp(targetPos.y + target.height + Tokens.spacing.small, padding, parent.height - tooltipHeight - padding);
            }

            x = newX;
            y = newY;
        });
    }

    parent: {
        if (!target)
            return null;
        if (target.Window && target.Window.contentItem)
            return target.Window.contentItem;
        let p = target;
        while (p && p.parent) {
            const parentItem = p.parent;
            if (parentItem && parentItem.anchors && parentItem.anchors.fill) {
                return parentItem;
            }
            p = parentItem;
        }
        return target.parent?.parent?.parent ?? target.parent?.parent ?? target.parent ?? target ?? null;
    }

    visible: tooltipVisible
    modal: false
    closePolicy: Popup.NoAutoClose
    padding: 0
    margins: 0
    background: Item {}

    onParentChanged: root._updateMaxContentWidth()

    onTooltipVisibleChanged: {
        if (tooltipVisible) {
            root._updateMaxContentWidth();
            Qt.callLater(updatePosition);
        }
    }
    Component.onCompleted: {
        root._updateMaxContentWidth();
        if (tooltipVisible) {
            updatePosition();
        }
    }

    enter: Transition {
        Anim {
            property: "opacity"
            from: 0
            to: 1
            type: Anim.FastEffects
        }
    }

    exit: Transition {
        Anim {
            property: "opacity"
            from: 1
            to: 0
            type: Anim.FastEffects
        }
    }

    contentItem: StyledRect {
        id: tooltipRect

        Config.screen: root.screenName
        Tokens.screen: root.screenName
        readonly property real _contentWidth: Math.min(Math.ceil(tooltipMeasure.implicitWidth), root._maxContentWidth)

        implicitWidth: _contentWidth + Tokens.padding.medium * 2
        implicitHeight: tooltipText.implicitHeight + Tokens.padding.large

        color: Colours.palette.m3surfaceContainerHighest
        radius: Tokens.rounding.medium
        antialiasing: true

        Elevation {
            anchors.fill: parent
            radius: parent.radius
            z: -1
            level: 3
        }

        // Hidden StyledText avoids TextMetrics' ink-box under-measurement on CJK glyphs
        // and prevents tooltipText's capped width from feeding back into its implicitWidth.
        StyledText {
            id: tooltipMeasure

            visible: false
            font: tooltipText.font
            text: root.text
        }

        StyledText {
            id: tooltipText

            anchors.centerIn: parent

            width: tooltipRect._contentWidth
            wrapMode: Text.WordWrap
            text: root.text
            color: Colours.palette.m3onSurface
            font: Tokens.font.body.small
        }
    }

    Connections {
        function onXChanged() {
            if (root.tooltipVisible)
                root.updatePosition();
        }
        function onYChanged() {
            if (root.tooltipVisible)
                root.updatePosition();
        }
        function onWidthChanged() {
            if (root.tooltipVisible)
                root.updatePosition();
        }
        function onHeightChanged() {
            if (root.tooltipVisible)
                root.updatePosition();
        }

        target: root.target
    }

    Connections {
        function onHoveredChanged() {
            if (target.hovered) {
                showTimer.start();
                if (timeout > 0) {
                    hideTimer.stop();
                    hideTimer.start();
                }
            } else {
                showTimer.stop();
                hideTimer.stop();
                tooltipVisible = false;
            }
        }

        target: root.target
    }

    Connections {
        function onWidthChanged(): void {
            root._updateMaxContentWidth();
        }

        target: root.parent
    }
}
