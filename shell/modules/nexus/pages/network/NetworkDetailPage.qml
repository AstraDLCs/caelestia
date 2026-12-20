pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Components
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property string ssid: nState.selectedNetworkSsid
    readonly property string uuid: nState.selectedNetworkUuid
    readonly property Nmcli.SavedProfile profile: Nmcli.savedConnectionProfiles.find(p => p.uuid === root.uuid) ?? null
    readonly property var ap: Nmcli.findNetwork(root.ssid)
    readonly property var details: Nmcli.wirelessDeviceDetails
    readonly property bool isActive: root.profile ? root.profile.active : (!!Nmcli.active && Nmcli.active.ssid === root.ssid)
    readonly property bool canConnect: !!root.profile && !root.isActive && !!root.ap

    property bool autoconnect: true

    function loadAutoconnect(): void {
        if (!root.uuid)
            return;
        Nmcli.getIpv4Config(root.uuid, cfg => {
            if (cfg)
                root.autoconnect = cfg.autoconnect;
        });
    }

    onApChanged: {
        if (!nState.networkDetailsFromSaved && !root.ap)
            nState.closeSubPage();
    }

    title: root.ssid || qsTr("Network")
    isSubPage: true

    Component.onCompleted: {
        Nmcli.getWirelessDeviceDetails("", () => {});
        loadAutoconnect();
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ButtonRow {
            Layout.bottomMargin: Tokens.spacing.large - parent.spacing
            Layout.alignment: Qt.AlignHCenter
            Layout.minimumWidth: Math.round(root.cappedWidth * (root.isActive || root.canConnect ? 0.7 : 0.5))
            spacing: Tokens.spacing.small

            NetworkActionButton {
                icon: "delete"
                label: qsTr("Forget")
                error: true
                shapeMorph: root.isActive
                visible: !!root.profile
                onClicked: {
                    Nmcli.forgetNetworkByUuid(root.uuid);
                    root.nState.closeSubPage();
                }
            }

            NetworkActionButton {
                icon: "wifi"
                label: qsTr("Connect")
                visible: root.canConnect
                onClicked: {
                    NetworkConnection.connectToSavedProfile(root.uuid);
                    root.nState.closeSubPage();
                }
            }

            NetworkActionButton {
                icon: "link_off"
                label: qsTr("Disconnect")
                visible: root.isActive
                onClicked: {
                    Nmcli.disconnectFromNetwork();
                    root.nState.closeSubPage();
                }
            }
        }

        SettingsSection {
            title: qsTr("Connection")
            visible: root.isActive

            SettingsRow {
                icon: "signal_wifi_4_bar"
                label: qsTr("Signal")
                readout: root.ap ? qsTr("%1%").arg(root.isActive ? WifiSignal.strength : root.ap.strength) : qsTr("Unavailable")
                visible: root.isActive
            }

            SettingsRow {
                icon: "lock"
                label: qsTr("Security")
                readout: root.ap?.security || qsTr("Open")
                visible: root.isActive
            }

            SettingsRow {
                icon: "graphic_eq"
                label: qsTr("Frequency")
                readout: root.ap && root.ap.frequency > 0 ? qsTr("%1 MHz").arg(root.ap.frequency) : qsTr("Unavailable")
                visible: root.isActive
            }

            SettingsRow {
                icon: "lan"
                label: qsTr("IP address")
                readout: root.details?.ipAddress || qsTr("Unavailable")
                visible: root.isActive
            }

            SettingsRow {
                icon: "router"
                label: qsTr("Gateway")
                readout: root.details?.gateway || qsTr("Unavailable")
                visible: root.isActive
            }

            SettingsRow {
                icon: "memory"
                label: qsTr("MAC address")
                readout: root.details?.macAddress || qsTr("Unavailable")
                visible: root.isActive
            }
        }

        SettingsSection {
            title: qsTr("Behavior")
            firstGroup: !root.isActive

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Connect automatically")
                subtext: qsTr("Join this network when it's in range")
                checked: root.autoconnect
                onToggled: {
                    root.autoconnect = checked;
                    Nmcli.setAutoconnect(root.uuid, checked, () => {});
                }
            }

            Ipv4ConfigSection {
                Layout.fillWidth: true
                connectionId: root.uuid
            }
        }
    }

    component NetworkActionButton: ButtonBase {
        id: action

        property string icon
        property string label
        property bool error

        fillWidth: true
        shapeMorph: true
        isRound: true
        inactiveColour: action.error ? Colours.palette.m3errorContainer : Colours.palette.m3primaryContainer
        inactiveOnColour: action.error ? Colours.palette.m3onErrorContainer : Colours.palette.m3onPrimaryContainer

        implicitWidth: actionLayout.implicitWidth + Tokens.padding.extraLarge * 2
        implicitHeight: actionLayout.implicitHeight + Tokens.padding.medium * 2

        ColumnLayout {
            id: actionLayout

            anchors.centerIn: parent
            spacing: 0

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: action.icon
                color: action.onColour
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: action.label
                color: action.onColour
            }
        }
    }
}
