pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

ConnectedRect {
    id: root

    property alias icon: icon.text
    property alias label: label.text
    property alias valueLabel: valueLabel.text
    property string subtext
    property real value
    property var reset
    property bool iconClickable: false
    property bool compact: false
    property real sliderWidth: 260

    readonly property bool inlineLayout: root.width >= root.sliderWidth + 360

    signal moved(value: real)
    signal interaction(value: real)
    signal released(value: real)
    signal iconClicked

    function stepLeft(): void {
        const step = 0.05;
        const next = Math.max(0, Math.round((root.value - step) * 100) / 100);
        root.moved(next);
        root.interaction(next);
        root.released(next);
    }

    function stepRight(): void {
        const step = 0.05;
        const next = Math.min(1, Math.round((root.value + step) * 100) / 100);
        root.moved(next);
        root.interaction(next);
        root.released(next);
    }

    Layout.fillWidth: true
    implicitHeight: rowLayout.implicitHeight + rowLayout.anchors.margins + rowLayout.anchors.topMargin

    GridLayout {
        id: rowLayout

        anchors.fill: parent
        anchors.margins: root.compact ? Tokens.padding.medium : Tokens.padding.largeIncreased
        anchors.topMargin: root.compact ? Tokens.padding.small : Tokens.padding.large
        anchors.rightMargin: Tokens.padding.medium
        columns: root.inlineLayout ? 2 : 1
        rows: root.inlineLayout ? 1 : 2
        flow: GridLayout.LeftToRight
        columnSpacing: root.compact ? Tokens.spacing.small : Tokens.spacing.medium
        rowSpacing: root.compact ? Tokens.spacing.small : Tokens.spacing.medium

        RowLayout {
            id: info

            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: root.compact ? Tokens.spacing.small : Tokens.spacing.medium

            MaterialIcon {
                id: icon

                visible: text !== ""
                color: root.enabled ? Colours.palette.m3onSurfaceVariant : Colours.disabledContent
                fontStyle: root.compact ? Tokens.font.icon.small : Tokens.font.icon.medium

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: root.iconClickable
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.iconClicked()
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: root.compact ? Tokens.spacing.extraSmall : Tokens.spacing.small

                StyledText {
                    id: label

                    Layout.fillWidth: true
                    font: Tokens.font.body.small
                    color: root.enabled ? Colours.palette.m3onSurface : Colours.disabledContent
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.subtext !== ""
                    text: root.subtext
                    color: root.enabled ? Colours.palette.m3onSurfaceVariant : Colours.disabledContent
                    font: Tokens.font.label.small
                    wrapMode: Text.Wrap
                }
            }
        }

        RowLayout {
            id: controls

            Layout.fillWidth: !root.inlineLayout
            Layout.alignment: Qt.AlignVCenter
            spacing: root.compact ? Tokens.spacing.small : Tokens.spacing.medium

            CustomMouseArea {
                function onWheel(event: WheelEvent): void {
                    const step = GlobalConfig.services.audioIncrement;
                    if (event.angleDelta.y > 0)
                        root.moved(Math.min(1, root.value + step));
                    else if (event.angleDelta.y < 0)
                        root.moved(Math.max(0, root.value - step));
                }

                Layout.fillWidth: true
                Layout.preferredWidth: root.inlineLayout ? root.sliderWidth : -1
                implicitWidth: root.sliderWidth
                implicitHeight: root.compact ? Tokens.padding.large : Tokens.padding.medium * 2

                StyledSlider {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    implicitHeight: parent.implicitHeight

                    radius: Tokens.rounding.small
                    value: root.value
                    enabled: root.enabled
                    onInteraction: v => {
                        root.moved(v);
                        root.interaction(v);
                    }
                    onReleased: v => root.released(v)
                }
            }

            StyledText {
                id: valueLabel

                color: root.enabled ? Colours.palette.m3onSurfaceVariant : Colours.disabledContent
                font: Tokens.font.body.small
            }

            SettingResetButton {
                Layout.alignment: Qt.AlignVCenter
                options: root.reset
            }
        }
    }
}
