pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls

SettingsRow {
    id: root

    required property var field
    required property var current

    readonly property string kind: root.field.type ?? ""
    readonly property var options: root.field.options ?? []
    readonly property real minimum: root.field.min ?? 0
    readonly property real maximum: root.field.max ?? 100
    readonly property real step: root.field.step ?? 1

    signal edited(var value)

    function defaultFor(): var {
        if (root.field.defaultValue !== undefined)
            return root.field.defaultValue;
        if (root.kind === "toggle")
            return false;
        if (root.kind === "text")
            return "";
        if (root.kind === "enum")
            return root.options.length > 0 ? root.options[0] : "";
        return 0;
    }

    icon: root.field.icon ?? ""
    label: root.field.label ?? ""
    subtext: root.field.description ?? ""
    reset: ({
        customGet: () => root.current,
        customSet: value => root.edited(value),
        customDef: root.defaultFor()
    })

    StyledSwitch {
        visible: root.kind === "toggle"

        checked: root.current === true
        onToggled: root.edited(checked)
    }

    RowLayout {
        visible: root.kind === "enum"
        spacing: Tokens.spacing.extraSmall

        Repeater {
            model: root.options

            delegate: ToggleButton {
                required property var modelData

                label: String(modelData)
                toggled: root.current === modelData
                onClicked: root.edited(modelData)
            }
        }
    }

    StyledTextField {
        visible: root.kind === "text"

        Layout.preferredWidth: Tokens.sizes.nexus.smallTextFieldWidth
        Layout.maximumWidth: Tokens.sizes.nexus.textFieldWidth
        text: root.current !== undefined && root.current !== null ? String(root.current) : ""
        placeholderText: root.field.placeholder ?? ""
        onTextEdited: root.edited(text)
    }

    CustomSpinBox {
        visible: root.kind === "number"

        Layout.preferredWidth: Math.min(Tokens.sizes.nexus.textFieldWidth, 240)
        min: root.minimum
        max: root.maximum
        step: root.step
        value: Number(root.current ?? root.minimum)
        onValueModified: value => root.edited(value)
    }
}
