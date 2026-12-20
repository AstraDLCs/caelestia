import Quickshell

PersistentProperties {
    property bool bar
    property bool dockPanel
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool sidebarSuspended
    // A sidebar a click opened belongs to that click: it stays up until it is dismissed
    // rather than following the pointer, which is what the pin says as a preference.
    property bool sidebarHeld
    property bool overview
    property bool skipLauncherAnim: false

    onSidebarChanged: {
        if (!sidebar)
            sidebarHeld = false;
    }
}
