
import QtQuick
import Caelestia.Services
import M3Shapes

Item {
    id: root

    property bool locked: true
    property bool viewVisible: false
    property string notification

    signal clearPassword()
    signal notificationRepeated()

    onViewVisibleChanged: {
        if (!viewVisible) {
            root.clearPassword();
            return;
        }
        if (viewVisible && lockScreenUi && lockScreenUi.ready && typeof lockScreenUi.ensureAuthenticating === "function") {
            lockScreenUi.ensureAuthenticating();
            if (lockScreenUi.activePasswordPill)
                lockScreenUi.activePasswordPill.forceActiveFocus();
        }
    }

    // kscreenlocker parents the wallpaper plugin item under the view root and shares one
    // `wallpaper` context property across every view, so the per-view wallpaper is the
    // root child that is not this lock screen.
    readonly property var viewWallpaper: {
        const kids = root.children;
        for (let i = 0; i < kids.length; ++i) {
            const child = kids[i];
            if (child && child !== lockScreenUi)
                return child;
        }
        return null;
    }

    readonly property bool showOnThisOutput: LockScreenMonitors.showsOn(Screen.name || "", Screen.virtualX, Screen.virtualY)

    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true
    implicitWidth: 800
    implicitHeight: 600

    LockScreenUi {
        id: lockScreenUi

        anchors.fill: parent
        viewVisible: root.viewVisible
        wallpaperItem: root.viewWallpaper
        showOnThisOutput: root.showOnThisOutput
    }
}
