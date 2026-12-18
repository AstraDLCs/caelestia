pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.services

/// Keeps the desktop pointer in step with the shell's light and dark mode. Each mode
/// has its own theme in the appearance config; the theme of the mode in effect is
/// written to KDE's cursor settings, and a change of mode applies the other one.
Singleton {
    id: root

    readonly property var appearance: GlobalConfig.appearance
    readonly property var themes: CursorThemeBridge.themes
    readonly property string lightTheme: root.appearance.cursorThemeLight
    readonly property string darkTheme: root.appearance.cursorThemeDark
    readonly property bool lightManaged: root.appearance.overrides.includes("cursorThemeLight")
    readonly property bool darkManaged: root.appearance.overrides.includes("cursorThemeDark")
    readonly property bool sizeManaged: root.appearance.overrides.includes("cursorSize")
    readonly property int size: root.sizeManaged ? root.appearance.cursorSize : CursorThemeBridge.currentSize
    // Without a cursor setting picked through the shell, the desktop keeps the pointer
    // it was configured with elsewhere instead of being reset to the schema default.
    readonly property bool configured: root.lightManaged || root.darkManaged || root.sizeManaged
    readonly property string modeTheme: Colours.currentLight ? root.lightTheme : root.darkTheme
    readonly property string theme: (Colours.currentLight ? root.lightManaged : root.darkManaged) ? root.modeTheme : CursorThemeBridge.currentTheme
    readonly property bool ready: Colours.schemeLoaded

    // What the desktop was last told to use, so a change that does not alter the
    // pointer (for example a palette edit in the same mode) does not reapply it.
    property string appliedTheme: ""
    property int appliedSize: 0

    function apply(force: bool): void {
        if (!root.ready)
            return;
        if (!root.configured && root.appliedTheme.length === 0)
            return;

        const theme = root.theme;
        if (!theme)
            return;
        if (!force && theme === root.appliedTheme && root.size === root.appliedSize)
            return;

        let applied = theme;
        if (!CursorThemeBridge.apply(applied, root.size)) {
            const fallback = CursorThemeBridge.currentTheme;
            if (!fallback || !CursorThemeBridge.apply(fallback, root.size))
                return;
            applied = fallback;
        }

        root.appliedTheme = applied;
        root.appliedSize = root.size;
    }

    function refresh(): void {
        CursorThemeBridge.refresh();
    }

    onThemeChanged: root.apply(false)
    onSizeChanged: root.apply(false)
    onReadyChanged: if (root.ready) root.apply(true)

    Component.onCompleted: root.apply(true)
}
