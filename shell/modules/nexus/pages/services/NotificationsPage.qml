import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Notifications")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Delivery")

            NavRow {
                icon: "notifications"
                label: qsTr("Notification Behavior")
                status: qsTr("Position, timeout, and display behavior")
                onClicked: root.nState.openSubPage("notificationPreferences")
            }

            NavRow {
                icon: "campaign"
                label: qsTr("System toasts")
                status: qsTr("Fullscreen behavior, appearance, and sound")
                onClicked: root.nState.openSubPage("toastPreferences")
            }
        }

        SettingsSection {
            title: qsTr("Automation")

            NavRow {
                icon: "tune"
                label: qsTr("System toast events")
                status: qsTr("Choose which system changes show a toast")
                onClicked: root.nState.openSubPage("toastEvents")
            }

            NavRow {
                icon: "do_not_disturb_on"
                label: qsTr("Focus Sessions")
                status: Focus.active ? qsTr("Running until %1").arg(Focus.activeEnd()) : qsTr("Do Not Disturb on a schedule")
                onClicked: root.nState.openSubPage("focus")
            }
        }
    }
}
