pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Bluetooth

QtObject {
    id: root

    property ShellScreen screen
    property bool isWindow
    property bool animatingContainer
    property int currentPageIdx: -1
    property int initialPageIdx: -1
    property string initialPageKey: ""
    property var openPages: []
    property bool searchOpen
    property string searchQuery

    property string selectedWallpaperCategory
    property BluetoothDevice selectedBtDevice
    property DesktopEntry selectedApp
    property string selectedOutput
    property int editingVpnIndex: -1
    property string selectedNetworkSsid
    property string selectedNetworkUuid
    property string selectedEthernetInterface
    property bool networkDetailsFromSaved

    property string pendingNetworkSsid: ""
    property string selectedPluginId: ""

    readonly property string rootPageKey: root.currentPageIdx >= 0 ? PageCompRegistry.defaultPageForCategory(root.currentPageIdx) : ""
    readonly property string activeSubPageKey: root.openPages.length > 0 ? root.openPages[root.openPages.length - 1] : root.rootPageKey
    readonly property bool hasOpenPages: root.openPages.length > 0

    signal close
    signal pageSelected(int pageIdx, string pageKey)
    signal subPageOpened(string pageKey)
    signal subPageClosed

    function goTo(pageIdx: int, pageKey: string): void {
        if (pageIdx < 0)
            return;
        const rootKey = PageCompRegistry.defaultPageForCategory(pageIdx);
        const target = pageKey !== "" ? pageKey : rootKey;
        root.currentPageIdx = pageIdx;
        root.openPages = target === rootKey ? [] : [target];
        root.pageSelected(pageIdx, target);
    }

    function goToPage(pageIdx: int): void {
        root.goTo(pageIdx, "");
    }

    function goToSubPage(pageIdx: int, pageKey: string): void {
        root.goTo(pageIdx, pageKey);
    }

    function openSubPage(pageKey: string): void {
        root.openPages = root.openPages.concat([pageKey]);
        root.subPageOpened(pageKey);
    }

    function closeSubPage(): void {
        if (root.openPages.length === 0)
            return;
        root.openPages = root.openPages.slice(0, -1);
        root.subPageClosed();
    }

    function resetToRoot(): void {
        if (root.openPages.length === 0)
            return;
        root.openPages = [];
        root.pageSelected(root.currentPageIdx, root.rootPageKey);
    }

    function openPluginDetail(pluginId: string): void {
        root.selectedPluginId = pluginId;
        root.openSubPage("pluginDetail");
    }

    function openNetworkDetail(ssid: string, uuid: string, fromSaved: bool): void {
        root.selectedNetworkSsid = ssid;
        root.selectedNetworkUuid = uuid;
        root.networkDetailsFromSaved = fromSaved;
        root.openSubPage("networkDetail");
    }

    Component.onCompleted: {
        if (root.currentPageIdx < 0)
            root.goTo(root.initialPageIdx >= 0 ? root.initialPageIdx : 0, root.initialPageKey);
    }
}
