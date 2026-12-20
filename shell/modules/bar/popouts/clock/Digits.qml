pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services

Row {
    id: root

    property string text
    property font font
    property color colour: Colours.palette.m3onSurface
    property bool animate

    property string prevText
    property real prevValue
    readonly property real digitWidth: {
        let w = 0;
        for (let i = 0; i < 10; i++)
            w = Math.max(w, metrics.advanceWidth(i.toString()));
        return Math.ceil(w);
    }

    baselineOffset: metrics.ascent

    onTextChanged: {
        const value = Number(text.replace(/\D/g, "")) || 0;
        const dir = value >= prevValue ? 1 : -1;
        const old = prevText;
        prevText = text;
        prevValue = value;

        if (!animate || !visible || old.length !== text.length)
            return;
        for (let i = 0; i < text.length; i++)
            if (old.charAt(i) !== text.charAt(i))
                (cells.itemAt(i) as Cell)?.roll(old.charAt(i), dir);
    }

    FontMetrics {
        id: metrics

        font: root.font
    }

    Repeater {
        id: cells

        model: root.text.length

        Cell {}
    }

    component Cell: Item {
        id: cell

        required property int index
        readonly property string ch: root.text.charAt(index)
        readonly property bool isDigit: ch >= "0" && ch <= "9"

        function roll(old: string, dir: int): void {
            ghost.text = old;
            rollAnim.dir = dir;
            rollAnim.restart();
        }

        implicitWidth: isDigit ? root.digitWidth : label.implicitWidth
        implicitHeight: label.implicitHeight
        baselineOffset: label.baselineOffset
        clip: rollAnim.running

        StyledText {
            id: label

            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.ch
            font: root.font
            color: root.colour
        }

        StyledText {
            id: ghost

            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            font: root.font
            color: root.colour
            opacity: 0
        }

        ParallelAnimation {
            id: rollAnim

            property int dir: 1

            Anim {
                target: label
                property: "y"
                from: cell.height * 0.8 * rollAnim.dir
                to: 0
                type: Anim.FastSpatial
            }
            Anim {
                target: label
                property: "opacity"
                from: 0
                to: 1
                type: Anim.FastEffects
            }
            Anim {
                target: ghost
                property: "y"
                from: 0
                to: -cell.height * 0.8 * rollAnim.dir
                type: Anim.FastSpatial
            }
            Anim {
                target: ghost
                property: "opacity"
                from: 1
                to: 0
                type: Anim.FastEffects
            }
        }
    }
}
