pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.nexus.common

SettingsRow {
    id: root

    property alias menuItems: splitButton.menuItems
    property alias active: splitButton.active
    property alias recommended: splitButton.recommended
    property alias fallbackText: splitButton.fallbackText
    property alias fallbackIcon: splitButton.fallbackIcon
    property alias menuOnTop: splitButton.menuOnTop
    readonly property alias splitButton: splitButton
    readonly property alias menu: splitButton.menu
    property alias expanded: splitButton.expanded

    property var _savedActive: null
    property bool switchVisible: false
    property bool switchChecked: false
    property string switchAccessibleName

    signal selected(item: MenuItem)
    signal switchToggled(checked: bool)

    function findActiveIndex(): int {
        const items = (menuItems ?? []).filter(i => i && i.visible);
        if (items.length === 0)
            return -1;
        const idx = items.indexOf(active);
        if (idx >= 0)
            return idx;
        if (active && active.value !== undefined) {
            for (let i = 0; i < items.length; i++) {
                if (items[i].value === active.value)
                    return i;
            }
        }
        return 0;
    }

    function cycleNext(): void {
        const items = (menuItems ?? []).filter(i => i && i.visible);
        if (items.length === 0)
            return;
        const curIdx = findActiveIndex();
        const nextIdx = curIdx < 0 ? 0 : (curIdx + 1) % items.length;
        const item = items[nextIdx];
        active = item;
        item?.clicked();
        root.selected(item);
    }

    function cyclePrev(): void {
        const items = (menuItems ?? []).filter(i => i && i.visible);
        if (items.length === 0)
            return;
        const curIdx = findActiveIndex();
        const prevIdx = curIdx <= 0 ? items.length - 1 : curIdx - 1;
        const item = items[prevIdx];
        active = item;
        item?.clicked();
        root.selected(item);
    }

    function openMenu(): void {
        _savedActive = active;
        splitButton.expanded = true;
    }

    function closeMenu(revert: bool): void {
        if (!splitButton.expanded)
            return;
        if (revert && _savedActive) {
            active = _savedActive;
            active?.clicked();
            root.selected(active);
        }
        splitButton.expanded = false;
        _savedActive = null;
    }

    function stepLeft(): void {
        cyclePrev();
    }

    function stepRight(): void {
        cycleNext();
    }

    function activate(): void {
        if (splitButton.expanded)
            root.closeMenu(false);
        else
            root.openMenu();
    }

    onClicked: root.openMenu()

    SplitButton {
        id: splitButton

        type: SplitButton.Tonal
        stateLayer.onClicked: splitButton.expanded = !splitButton.expanded
        menu.onItemSelected: item => root.selected(item)
    }

    StyledSwitch {
        id: visibilitySwitch

        visible: root.switchVisible
        checked: root.switchChecked
        cLayer: 2
        Accessible.name: root.switchAccessibleName
        onToggled: root.switchToggled(checked)
    }
}
