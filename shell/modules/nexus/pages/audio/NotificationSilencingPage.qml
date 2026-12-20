pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Muted Apps")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        PolicySection {
            title: qsTr("Notifications turned off")
            description: qsTr("Nothing arrives from these applications: no banner, no sound, and nothing added to the notification list.")
            status: qsTr("Turn its notifications off completely")
            apps: GlobalConfig.notifs.mutedApps
            write: apps => {
                GlobalConfig.notifs.mutedApps = apps;
                GlobalConfig.save();
            }
        }

        PolicySection {
            title: qsTr("Notifications without sound")
            description: qsTr("These applications still show their notifications. Only the sound is skipped.")
            status: qsTr("Keep its notifications, drop the sound")
            apps: GlobalConfig.audio.sounds.disabledNotifApps
            write: apps => {
                GlobalConfig.audio.sounds.disabledNotifApps = apps;
                GlobalConfig.save();
            }
        }
    }

    component PolicySection: SettingsSection {
        id: section

        required property string title
        required property string description
        required property string status
        required property var apps
        required property var write

        property bool first

        function add(name: string): void {
            const wanted = name.trim();
            if (wanted === "" || section.apps.includes(wanted))
                return;

            section.write([...section.apps, wanted]);
        }

        function remove(name: string): void {
            section.write(section.apps.filter(app => app !== name));
        }

        Layout.fillWidth: true
        first: section.first
        title: section.title
        description: section.description

        AppPickerRow {
            icon: "add"
            label: qsTr("Add an application")
            status: section.status
            exclude: Array.from(section.apps)
            onSelected: name => section.add(name)
        }

        Flow {
            Layout.fillWidth: true
            visible: section.apps.length > 0
            spacing: Tokens.spacing.small

            Repeater {
                model: section.apps

                delegate: RemovableChip {
                    required property string modelData

                    label: modelData
                    onRemoved: section.remove(modelData)
                }
            }
        }
    }
}
