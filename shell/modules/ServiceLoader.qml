import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

Scope {
    Component.onCompleted: {
        ConfigMigrations;
        Notifs;
        Cursors;
        WindowRounding;
    }

    Timer {
        id: deferredServices

        interval: 250
        repeat: false
        running: true

        onTriggered: {
            IdleInhibitor;
            Chrono;
            GameMode;
            Players;
            Brightness;
            Weather.reload();
            WorkspaceTrackerGuard;
            PlasmaWidgets;
            TrayRegistry;
            WindowPlacement;

            if (GlobalConfig.utilities.vpn.enabled)
                VPN;
        }
    }
}
