pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Singleton {
    id: root

    function interactive(screenName: string): bool {
        if (ContextMenuStore.editMode || WidgetEditor.active)
            return true;
        const drawers = Visibilities.screens;
        const monitor = Kwin.monitorFor(Kwin.screenForName(screenName));
        const vis = drawers.get(monitor) ?? drawers.get(screenName);
        if (vis?.overview)
            return true;
        return DesktopLayout.controllerFor(screenName)?.renameActive === true;
    }

    function widgetsActive(screenName: string): bool {
        const background = GlobalConfig.forScreen(screenName).background;
        if (!background.onlyRunWidgetsWhenVisible)
            return true;
        return root.interactive(screenName) || !Kwin.windowHidesDesktopWidgets(screenName, false);
    }
}
