pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components

Flow {
    id: root

    property var models: []
    property string activeFilter: "all"
    property bool revealed: true
    property bool entranceAnimate: false

    signal filterSelected(string key)

    function focusChip(index: int): bool {
        if (index < 0 || index >= repeater.count)
            return false;
        const chip = repeater.itemAt(index);
        if (!chip)
            return false;
        chip.forceActiveFocus();
        return true;
    }

    function focusSelected(): bool {
        const selected = root.models.findIndex(model => model.key === root.activeFilter);
        return root.focusChip(selected >= 0 ? selected : 0);
    }

    Layout.fillWidth: true
    Layout.topMargin: Tokens.spacing.medium
    Layout.bottomMargin: Tokens.spacing.medium
    spacing: Tokens.spacing.small
    opacity: root.revealed ? 1 : 0

    Behavior on opacity {
        enabled: root.entranceAnimate && Tokens.anim.enabled

        Anim {
            type: Anim.FastEffects
        }
    }

    Repeater {
        id: repeater

        model: root.models

        delegate: CategoryChip {
            id: chip

            required property var modelData
            required property int index

            label: modelData.label
            icon: modelData.icon
            count: modelData.count
            selected: root.activeFilter === modelData.key
            onActivated: root.filterSelected(modelData.key)
            onPreviousRequested: root.focusChip(index - 1)
            onNextRequested: root.focusChip(index + 1)
        }
    }
}
