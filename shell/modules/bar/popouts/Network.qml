pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils

ColumnLayout {
    id: root

    required property PopoutState popouts

    property string view: "wireless"
    property var passwordNetwork: null
    /// Which section is showing: `""`, `"details"`, `"vpn"` or `"password"`. One value rather
    /// than a flag each, so two of them cannot be open at once — and the rows they hang off
    /// are rebuilt whenever the scan reorders the list, so this is the popout's state.
    /// `"details"` is one network's menu: its addresses and the button that disconnects when
    /// it is the one in use, and the button that joins it when it is not. Which network that
    /// is lives in `openSsid`: a press on a row opens a menu, it does not connect.
    property string openSection: ""
    property string openSsid: ""
    property bool _isSidebarOpen: false

    readonly property var activeDeviceDetails: root.view === "wireless" ? Nmcli.wirelessDeviceDetails : Nmcli.ethernetDeviceDetails
    readonly property var activeDetails: {
        const d = root.activeDeviceDetails;
        if (!d || typeof d !== "object" || Object.keys(d).length === 0)
            return { rows: [] };

        const dnsList = Array.isArray(d.dns) ? d.dns : [];
        return {
            rows: [
                { label: qsTr("IP address"), value: d.ipAddress ?? "" },
                { label: qsTr("Subnet mask"), value: d.subnet ?? "" },
                { label: qsTr("Gateway"), value: d.gateway ?? "" },
                { label: qsTr("DNS"), value: dnsList.join(", ") },
                { label: qsTr("MAC address"), value: d.macAddress ?? "" }
            ]
        };
    }

    property real scaleOffset: 1.0
    property real fontScale: 1.0

    function listHeight(list: var): real {
        const rows = Math.min(list.count, 5);
        if (rows <= 0)
            return 0;
        if (list.rowHeight <= 0)
            return list.contentHeight;
        const capped = rows * list.rowHeight + (rows - 1) * list.spacing;
        if (list.count <= 5)
            return Math.max(list.contentHeight, capped);
        return capped;
    }

    function joinNetwork(network: var): void {
        if (!network)
            return;
        NetworkConnection.handleConnect(network, null, target => {
            const networkSnapshot = {
                ssid: target.ssid,
                bssid: target.bssid || "",
                isSecure: target.isSecure ?? true,
                strength: target.strength ?? 0
            };
            NetworkConnection.passwordNetwork = networkSnapshot;
            root.passwordNetwork = networkSnapshot;
            root.openSection = "password";
            root.popouts.currentName = "wirelesspassword";
        });
    }

    // Ask for the device by what it is rather than by the name carried in the last snapshot: a
    // name the service cannot resolve leaves it with no details at all, and the menu then
    // alternates between the addresses and an empty list on every open. The empty name is the
    // service's own "the wireless device that is activated", which is the link this menu is
    // about. The addresses describe that link, so only its own row shows them.
    onOpenSectionChanged: {
        if (root.openSection === "details" && Nmcli.active?.ssid === root.openSsid)
            Nmcli.getWirelessDeviceDetails("", () => {});
    }

    spacing: Tokens.spacing.medium * scaleOffset
    width: _isSidebarOpen ? Math.max(300 * scaleOffset, (Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) * scaleOffset) - Tokens.padding.extraLargeIncreased) : 400 * scaleOffset

    RowLayout {
        Layout.topMargin: Tokens.padding.small * root.scaleOffset
        Layout.leftMargin: Tokens.padding.small * root.scaleOffset
        Layout.rightMargin: Tokens.padding.small * root.scaleOffset
        Layout.fillWidth: true
        spacing: Tokens.spacing.small * root.scaleOffset

        StyledText {
            Layout.fillWidth: true
            text: qsTr("Network")
            font.weight: 500
            font.pointSize: Tokens.font.title.small.pointSize * root.fontScale
        }

        StyledText {
            visible: root.view === "wireless"
            text: qsTr("%1 networks").arg(Nmcli.networks.length)
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }

        StyledText {
            visible: root.view === "ethernet"
            text: qsTr("%1 devices").arg(Nmcli.ethernetDevices.length)
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
        }

        // The profiles are a header button rather than a section: a section spent a row
        // whether or not it was open, and the list only matters while someone is picking one.
        IconButton {
            visible: root.view === "wireless" && Nmcli.vpnConnections.length > 0
            icon: "vpn_key"
            font: Tokens.font.icon.medium
            type: IconButton.Tonal
            isRound: true
            isToggle: true
            checked: root.openSection === "vpn"
            accessibleName: qsTr("Show VPN profiles")
            inactiveColour: Colours.tPalette.m3surfaceContainerHigh
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: root.openSection = root.openSection === "vpn" ? "" : "vpn"
        }

        Item {
            visible: root.view === "wireless"

            implicitWidth: scanButton.implicitWidth
            implicitHeight: scanButton.implicitHeight
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: implicitHeight

            IconButton {
                id: scanButton

                anchors.fill: parent
                icon: "wifi_find"
                font: Tokens.font.icon.medium
                type: IconButton.Tonal
                isRound: true
                accessibleName: qsTr("Rescan networks")
                inactiveColour: Colours.tPalette.m3surfaceContainerHigh
                inactiveOnColour: Colours.palette.m3onSurfaceVariant
                disabled: Nmcli.scanning || !Nmcli.wifiEnabled
                onClicked: Nmcli.rescanWifi()
            }

            CircularIndicator {
                anchors.fill: parent
                visible: Nmcli.scanning
                strokeWidth: Tokens.padding.extraSmall * root.scaleOffset
                bgColour: "transparent"
                running: Nmcli.scanning
            }
        }

        IconButton {
            icon: "settings"
            font: Tokens.font.icon.medium
            type: IconButton.Tonal
            isRound: true
            inactiveColour: Colours.tPalette.m3surfaceContainerHigh
            inactiveOnColour: Colours.palette.m3onSurfaceVariant
            onClicked: root.popouts.detachRequested("network")
        }
    }

    StyledRect {
        Layout.fillWidth: true
        implicitWidth: cardLayout.implicitWidth + Tokens.padding.medium * 2 * root.scaleOffset
        implicitHeight: cardLayout.implicitHeight + Tokens.padding.medium * 2 * root.scaleOffset
        radius: Tokens.rounding.medium * root.scaleOffset
        color: Colours.tPalette.m3surfaceContainer
        clip: true

        ColumnLayout {
            id: cardLayout

            width: parent.width - Tokens.padding.medium * 2 * root.scaleOffset
            x: Tokens.padding.medium * root.scaleOffset
            y: Tokens.padding.medium * root.scaleOffset
            spacing: Tokens.spacing.small * root.scaleOffset

            ListView {
                id: networkList

                property real rowHeight: Tokens.font.icon.medium.pointSize * root.fontScale + Tokens.padding.small * 2 * root.scaleOffset

                visible: root.view === "wireless"
                Layout.fillWidth: true
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                spacing: Tokens.spacing.extraSmall * root.scaleOffset
                implicitHeight: root.listHeight(networkList)
                model: ScriptModel {
                    values: [...Nmcli.networks].sort((a, b) => {
                        if (a.active !== b.active)
                            return b.active - a.active;
                        return b.strength - a.strength;
                    })
                }

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: networkList
                }

                delegate: StyledRect {
                    id: networkItem

                    required property Nmcli.AccessPoint modelData
                    readonly property string ssid: networkItem.modelData?.ssid ?? ""
                    readonly property bool isConnecting: Nmcli.connectingSsid === networkItem.modelData?.ssid
                    readonly property bool loading: networkItem.isConnecting
                    readonly property bool active: networkItem.modelData?.active ?? false
                    // Every row has a menu, and only the one it belongs to knows it is open: the
                    // list is rebuilt whenever the scan reorders it, so the row cannot keep it.
                    readonly property bool disclosable: networkItem.ssid !== ""
                    readonly property bool disclosed: networkItem.disclosable && root.openSection === "details" && root.openSsid === networkItem.ssid

                    // A press on the row and a press on its chevron do the same thing, so they ask
                    // the same question: is this row's menu the one that is open? A double click's
                    // second release arrives as its own signal, so opening is the answer it gets:
                    // one gesture must not open and close the menu by turns.
                    function openDisclosure(): void {
                        root.openSsid = networkItem.ssid;
                        root.openSection = "details";
                    }
                    function toggleDisclosure(): void {
                        if (root.openSection === "details" && root.openSsid === networkItem.ssid)
                            root.openSection = "";
                        else
                            openDisclosure();
                    }

                    width: ListView.view.width
                    implicitHeight: networkColumn.implicitHeight + Tokens.padding.small * 2 * root.scaleOffset
                    radius: Tokens.rounding.small * root.scaleOffset
                    color: networkItem.active ? Colours.tPalette.m3surfaceContainerHigh : "transparent"

                    Behavior on color {
                        CAnim {}
                    }

                    ColumnLayout {
                        id: networkColumn

                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small * root.scaleOffset
                        spacing: Tokens.spacing.extraSmall * root.scaleOffset * disclosureHost.shown
                        // The chevron below carries its own press area, and it can only sit above
                        // the row's press area if the column it belongs to does.
                        z: 1

                        RowLayout {
                            id: networkRow

                            // The cap counts a closed row, and this is the closed row's height: the line
                            // of icon and name, plus the row's padding. Measured here rather than from
                            // the whole delegate because the menu below grows the delegate, and a row
                            // opened and closed would otherwise teach the cap its own expanded height.
                            onImplicitHeightChanged: {
                                const height = networkRow.implicitHeight + Tokens.padding.small * 2 * root.scaleOffset;
                                if (height > networkList.rowHeight)
                                    networkList.rowHeight = height;
                            }

                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small * root.scaleOffset

                            MaterialIcon {
                                text: Icons.getNetworkIcon(networkItem.modelData?.strength ?? 0)
                                color: networkItem.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                            }

                            MaterialIcon {
                                visible: networkItem.modelData?.isSecure ?? false
                                text: "lock"
                                color: Colours.palette.m3onSurfaceVariant
                                fontStyle.pointSize: Tokens.font.icon.small.pointSize * root.fontScale
                            }

                            StyledText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 0
                                elide: Text.ElideRight
                                text: networkItem.modelData?.ssid ?? ""
                                color: networkItem.active ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                                font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                            }

                            RowLayout {
                                spacing: Tokens.spacing.small * root.scaleOffset

                                // The chevron keeps its own press area: a ripple stretched across
                                // the tick beside it grew from the middle of the pair instead of
                                // from the arrow the press was actually about.
                                Item {
                                    visible: networkItem.disclosable
                                    Layout.preferredWidth: Tokens.font.icon.medium.pointSize * root.scaleOffset
                                    Layout.preferredHeight: width

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: "expand_more"
                                        rotation: networkItem.disclosed ? 180 : 0
                                        color: Colours.palette.m3primary
                                        fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                                        opacity: networkItem.loading ? 0 : 1

                                        Behavior on rotation {
                                            Anim {
                                                type: Anim.StandardSmall
                                            }
                                        }
                                    }

                                    StateLayer {
                                        anchors.fill: parent
                                        radius: Tokens.rounding.full
                                        showHoverBackground: false
                                        disabled: networkItem.loading
                                        onClicked: networkItem.toggleDisclosure()
                                        onDoubleClicked: networkItem.openDisclosure()
                                    }
                                }

                                Item {
                                    Layout.preferredWidth: Tokens.font.icon.medium.pointSize * root.scaleOffset
                                    Layout.preferredHeight: width

                                    CircularIndicator {
                                        anchors.fill: parent
                                        running: networkItem.loading
                                    }

                                    MaterialIcon {
                                        anchors.centerIn: parent
                                        text: networkItem.active ? "check_circle" : "radio_button_unchecked"
                                        color: networkItem.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                        fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                                        opacity: networkItem.loading ? 0 : 1

                                        Behavior on opacity {
                                            Anim {
                                                type: Anim.DefaultEffects
                                            }
                                        }
                                        Behavior on color {
                                            CAnim {}
                                        }
                                    }
                                }
                            }
                        }

                        // The menu drops out of the row it belongs to rather than appearing at full
                        // size: the host carries the height and clips what is inside it, so the rows
                        // below move down with it instead of jumping. Its height, the gap above it
                        // and the fade all follow one progress, on the curve that lands flat: a
                        // height that runs past nothing and back reads as a shake of the rows
                        // below, so the progress is also held between shut and open.
                        Item {
                            id: disclosureHost

                            readonly property real openHeight: disclosureColumn.implicitHeight + Tokens.padding.extraSmall * root.scaleOffset
                            readonly property real shown: Math.max(0, Math.min(1, progress))
                            property real progress: networkItem.disclosed ? 1 : 0

                            Layout.fillWidth: true
                            Layout.leftMargin: Math.round((Tokens.font.icon.medium.pointSize + Tokens.spacing.small) * root.scaleOffset)
                            implicitHeight: Math.round(shown * openHeight)
                            clip: true

                            Behavior on progress {
                                Anim {
                                    type: Anim.Emphasized
                                }
                            }

                            ColumnLayout {
                                id: disclosureColumn

                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                spacing: Tokens.spacing.extraSmall * root.scaleOffset
                                opacity: disclosureHost.shown

                                Repeater {
                                    model: networkItem.active ? root.activeDetails.rows : []

                                    RowLayout {
                                        required property var modelData

                                        visible: (modelData?.value ?? "") !== ""

                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small * root.scaleOffset

                                        StyledText {
                                            text: modelData?.label ?? ""
                                            color: Colours.palette.m3onSurfaceVariant
                                            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignRight
                                            text: modelData?.value ?? ""
                                            color: Colours.palette.m3onSurfaceVariant
                                            elide: Text.ElideRight
                                            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                                        }
                                    }
                                }

                                // The menu holds the only button that changes the link. The row itself
                                // opens the menu, so a press meant to look at a network cannot join it
                                // by accident - nor drop the connection that is up.
                                IconTextButton {
                                    Layout.topMargin: Tokens.spacing.extraSmall * root.scaleOffset
                                    Layout.fillWidth: true
                                    text: networkItem.active ? qsTr("Disconnect") : qsTr("Connect")
                                    icon: networkItem.active ? "link_off" : "link"
                                    verticalPadding: Tokens.padding.extraSmall * root.scaleOffset
                                    inactiveColour: networkItem.active ? Colours.palette.m3errorContainer : Colours.palette.m3primary
                                    inactiveOnColour: networkItem.active ? Colours.palette.m3onErrorContainer : Colours.palette.m3onPrimary
                                    opacity: Math.min(1, Math.max(0, disclosureHost.shown - 0.5) * 2)
                                    onClicked: {
                                        root.openSection = "";
                                        if (networkItem.active)
                                            Nmcli.disconnectFromNetwork();
                                        else
                                            root.joinNetwork(networkItem.modelData);
                                    }

                                    // The link can come up or go down while this menu is open, and the
                                    // button says which of the two it is: the colours fade between them
                                    // rather than swapping under the pointer mid-press.
                                    Behavior on inactiveColour {
                                        CAnim {}
                                    }
                                    Behavior on inactiveOnColour {
                                        CAnim {}
                                    }
                                }
                            }
                        }
                    }

                    StateLayer {
                        anchors.fill: parent
                        radius: networkItem.radius
                        disabled: networkItem.loading || !Nmcli.wifiEnabled

                        // A press opens the network's menu, whichever network it is. Joining one
                        // is the button inside, so the row cannot connect by being clicked.
                        onClicked: networkItem.toggleDisclosure()
                        onDoubleClicked: networkItem.openDisclosure()
                    }
                }
            }

            // The profiles hang under the button that opens them and cost nothing while it is
            // shut, which is what the section they used to live in could not say.
            ListView {
                id: vpnList

                visible: root.view === "wireless" && root.openSection === "vpn"
                model: Nmcli.vpnConnections
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.extraSmall * root.scaleOffset
                Layout.rightMargin: Tokens.padding.extraSmall * root.scaleOffset
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                spacing: Tokens.spacing.extraSmall * root.scaleOffset
                implicitHeight: visible ? Math.min(contentHeight, Tokens.sizes.bar.networkVpnListMaxHeight * root.scaleOffset) : 0

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: vpnList
                }

                add: Transition {
                    Anim {
                        property: "opacity"
                        from: 0
                        to: 1
                        type: Anim.FastEffects
                    }
                    Anim {
                        property: "y"
                        type: Anim.FastSpatial
                    }
                }
                remove: Transition {
                    Anim {
                        property: "opacity"
                        to: 0
                        type: Anim.FastEffects
                    }
                }
                move: Transition {
                    Anim {
                        property: "y"
                        type: Anim.FastSpatial
                    }
                }
                displaced: Transition {
                    Anim {
                        property: "y"
                        type: Anim.FastSpatial
                    }
                }

                delegate: StyledRect {
                    id: vpnItem

                    required property var modelData
                    readonly property bool loading: Nmcli.vpnPendingConnection === modelData?.name

                    width: ListView.view.width
                    implicitHeight: vpnRow.implicitHeight + Tokens.padding.small * 2 * root.scaleOffset
                    radius: Tokens.rounding.small * root.scaleOffset
                    color: vpnItem.modelData?.connected ? Colours.tPalette.m3surfaceContainerHigh : "transparent"

                    RowLayout {
                        id: vpnRow

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.medium * root.scaleOffset
                        anchors.rightMargin: Tokens.padding.medium * root.scaleOffset
                        spacing: Tokens.spacing.small * root.scaleOffset

                        MaterialIcon {
                            text: "vpn_key"
                            color: vpnItem.modelData?.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                            fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            elide: Text.ElideRight
                            text: vpnItem.modelData?.name ?? ""
                            color: vpnItem.modelData?.connected ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                        }

                        Item {
                            Layout.preferredWidth: Tokens.font.icon.medium.pointSize * root.scaleOffset
                            Layout.preferredHeight: width

                            CircularIndicator {
                                anchors.fill: parent
                                running: vpnItem.loading
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: vpnItem.modelData?.connected ? "check_circle" : "radio_button_unchecked"
                                color: vpnItem.modelData?.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                                opacity: vpnItem.loading ? 0 : 1
                            }
                        }
                    }

                    StateLayer {
                        anchors.fill: parent
                        radius: vpnItem.radius
                        disabled: vpnItem.loading

                        onClicked: {
                            if (vpnItem.modelData?.connected) {
                                Nmcli.disconnectVpn(vpnItem.modelData.name, () => {});
                            } else if (vpnItem.modelData?.name) {
                                Nmcli.connectVpn(vpnItem.modelData.name, () => {});
                            }
                        }
                    }
                }
            }

            ListView {
                id: ethernetList

                property real rowHeight: Tokens.font.icon.medium.pointSize * root.fontScale + Tokens.padding.small * 2 * root.scaleOffset

                visible: root.view === "ethernet"
                Layout.fillWidth: true
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                spacing: Tokens.spacing.extraSmall * root.scaleOffset
                implicitHeight: root.listHeight(ethernetList)
                model: ScriptModel {
                    values: [...Nmcli.ethernetDevices].sort((a, b) => {
                        if (a.connected !== b.connected)
                            return b.connected - a.connected;
                        return (a.iface || "").localeCompare(b.iface || "");
                    })
                }

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: ethernetList
                }

                delegate: StyledRect {
                    id: ethernetItem

                    required property Nmcli.EthernetDevice modelData
                    readonly property bool loading: false

                    width: ListView.view.width
                    implicitHeight: ethernetRow.implicitHeight + Tokens.padding.small * 2 * root.scaleOffset
                    radius: Tokens.rounding.small * root.scaleOffset
                    color: ethernetItem.modelData?.connected ? Colours.tPalette.m3surfaceContainerHigh : "transparent"

                    onImplicitHeightChanged: if (ethernetItem.implicitHeight > ethernetList.rowHeight) ethernetList.rowHeight = ethernetItem.implicitHeight

                    RowLayout {
                        id: ethernetRow

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.medium * root.scaleOffset
                        anchors.rightMargin: Tokens.padding.medium * root.scaleOffset
                        spacing: Tokens.spacing.small * root.scaleOffset

                        MaterialIcon {
                            text: "cable"
                            color: ethernetItem.modelData?.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                            fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 0
                            elide: Text.ElideRight
                            text: ethernetItem.modelData?.iface || qsTr("Unknown")
                            color: ethernetItem.modelData?.connected ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                            font.pointSize: Tokens.font.body.small.pointSize * root.fontScale
                        }

                        Item {
                            Layout.preferredWidth: Tokens.font.icon.medium.pointSize * root.scaleOffset
                            Layout.preferredHeight: width

                            CircularIndicator {
                                anchors.fill: parent
                                running: ethernetItem.loading
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                text: ethernetItem.modelData?.connected ? "check_circle" : "radio_button_unchecked"
                                color: ethernetItem.modelData?.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                fontStyle.pointSize: Tokens.font.icon.medium.pointSize * root.fontScale
                                opacity: ethernetItem.loading ? 0 : 1
                            }
                        }
                    }

                    StateLayer {
                        anchors.fill: parent
                        radius: ethernetItem.radius
                        disabled: ethernetItem.loading

                        onClicked: {
                            if (ethernetItem.modelData?.connected && ethernetItem.modelData?.connection) {
                                Nmcli.disconnectEthernet(ethernetItem.modelData.connection, () => {});
                            } else if (ethernetItem.modelData) {
                                Nmcli.connectEthernet(ethernetItem.modelData.connection || "", ethernetItem.modelData.iface || "", () => {});
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        function onActiveChanged(): void {
            if (root.openSection === "password" && root.passwordNetwork && Nmcli.active && Nmcli.active.ssid === root.passwordNetwork.ssid) {
                root.openSection = "";
                root.passwordNetwork = null;
            }
        }

        target: Nmcli
    }

    Connections {
        function onCurrentNameChanged(): void {
            if (root.popouts.currentName !== "wirelesspassword" && root.openSection === "password") {
                root.openSection = "";
                root.passwordNetwork = null;
            }
        }

        target: root.popouts
    }
}
