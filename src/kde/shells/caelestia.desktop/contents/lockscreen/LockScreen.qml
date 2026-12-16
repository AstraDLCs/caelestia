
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

    readonly property var viewWallpaper: {
        const kids = root.children;
        for (let i = 0; i < kids.length; ++i) {
            if (kids[i] !== lockScreenUi)
                return kids[i];
        }
        return null;
    }

    LayoutMirroring.enabled: Application.layoutDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true
    implicitWidth: 800
    implicitHeight: 600

    LockScreenUi {
        id: lockScreenUi

        anchors.fill: parent
        viewVisible: root.viewVisible
        wallpaperItem: root.viewWallpaper
    }
}
