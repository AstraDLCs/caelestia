import QtQuick
import qs.services

QtObject {
    id: root

    property string currentName
    property bool hasCurrent
    property string sourcePanel: ""
    // Where the open popout is centred along the bar. It lives with the state rather than
    // on the bar's wrapper because the tray's box hands its icons this object, and an icon
    // opens its menu through the same path the bar's own icons use.
    property real currentCenter
    property bool staysOpen: false
    // The launcher owns hover while it is open: the pointer crossing the bar on
    // its way to a tray icon must not open a preview under it, and the bar must
    // not close what the launcher's own dismissal owns.
    readonly property bool hoverSuppressed: Visibilities.launcherOpen
    property var dockModel: null
    property var tasksModel: null
    property string selectedClientAddress: ""
    property bool sidebarOpen: false
    property bool isHorizontal: true

    property Connections _focusWatch: Connections {
        function onActiveWindowChanged(): void {
            if (root.hasCurrent && root.staysOpen && Kwin.activeWindow?.class)
                root.hasCurrent = false;
        }

        target: Kwin
    }

    signal detachRequested(mode: string)

    onHasCurrentChanged: {
        if (hasCurrent)
            Visibilities.closeTransients("popouts");
        if (!hasCurrent)
            root.staysOpen = false;
    }
    onCurrentNameChanged: root.staysOpen = false
}
