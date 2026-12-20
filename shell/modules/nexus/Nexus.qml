pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Caelestia.Blobs
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

Item {
    id: root

    property int initialPageIdx: 0
    property string initialSubPage: ""
    readonly property bool windowActive: Window.window ? Window.window.active : false

    readonly property int minWindowWidth: Tokens.sizes.nexus.minWidth
    readonly property int minWindowHeight: Tokens.sizes.nexus.minHeight

    readonly property NexusState nState: NexusState {
        id: nState

        initialPageIdx: root.initialPageIdx
        initialPageKey: root.initialSubPage || ""

        onClose: root.requestClose()
        onCurrentPageIdxChanged: {
            if (root.navigatingFromSearch)
                return;
            root.activePane = 0;
            pages.clearSelection();
        }
        onActiveSubPageKeyChanged: GlobalConfig.nexus.lastPageKey = activeSubPageKey
    }
    property color blobColour: Colours.tPalette.m3surfaceContainerLow
    property int activePane: 0
    property bool navigatingFromSearch: false
    readonly property bool hasActiveInputField: root.isInputField(Window.window ? Window.window.activeFocusItem : null)
    readonly property var targetScreen: nState.screen ?? Window.window?.screen ?? Screens.screens[0] ?? Quickshell.screens[0]

    signal close

    function requestClose(): void {
        root.close();
    }

    function isInputField(item: var): bool {
        let cur = item;
        while (cur) {
            if (cur.cursorPosition !== undefined || cur.inputMethodHints !== undefined || cur.capturedKey !== undefined)
                return true;
            cur = cur.parent ?? null;
        }
        return false;
    }

    function focusSearchBar(): void {
        root.activePane = 0;
        pages.clearSelection();
        navPane.focusSearchBar();
    }

    function clearSearchFocus(): void {
        navPane.clearSearchFocus();
        root.forceActiveFocus();
    }

    function navPaneWidth(): int {
        return Math.min(Tokens.sizes.nexus.maxNavWidth, Math.max(280, Math.round(root.width * 0.32)));
    }

    function moveUp(): void {
        if (root.activePane === 1)
            pages.moveUp();
        else
            navPane.moveUp();
    }

    function moveDown(): void {
        if (root.activePane === 1)
            pages.moveDown();
        else
            navPane.moveDown();
    }

    function leaveContent(): void {
        pages.clearSelection();
        root.activePane = 0;
        navPane.selectCurrentOrFirst();
    }

    function goLeft(): void {
        if (root.activePane !== 1)
            return;
        if (pages.stepLeft())
            return;
        if (root.nState.hasOpenPages)
            WindowFactory.goBack();
        else
            root.leaveContent();
    }

    function goRight(): void {
        if (root.activePane === 1) {
            if (!pages.stepRight())
                pages.activateSelected();
            return;
        }
        const wasSearchOpen = root.nState.searchOpen;
        navPane.activateSelected();
        if (!wasSearchOpen) {
            root.activePane = 1;
            pages.selectFirst();
        }
    }

    function activateSelected(): void {
        if (root.activePane === 1) {
            pages.activateSelected();
            return;
        }
        const wasSearchOpen = root.nState.searchOpen;
        navPane.activateSelected();
        if (!wasSearchOpen) {
            root.activePane = 1;
            pages.selectFirst();
        }
    }

    function currentFlickable(): var {
        let item = pages.currentItem;
        while (item) {
            if (item.flickable !== undefined)
                return item.flickable;
            item = item.currentItem ?? null;
        }
        return null;
    }

    function scrollCurrentPage(event: var): bool {
        if (event.x <= navPane.x + navPane.width)
            return false;

        const f = root.currentFlickable();
        if (!f || !f.interactive)
            return false;

        const pos = f.mapFromItem(root, event.x, event.y);
        if (pos.x >= 0 && pos.y >= 0 && pos.x <= f.width && pos.y <= f.height)
            return false;

        const maxY = Math.max(0, f.contentHeight - f.height);
        if (maxY <= 0)
            return false;

        f.contentY = Math.max(0, Math.min(maxY, f.contentY - event.angleDelta.y));
        return true;
    }

    implicitHeight: (targetScreen ? targetScreen.height : 1080) * Tokens.sizes.nexus.heightMult
    implicitWidth: implicitHeight * Tokens.sizes.nexus.ratio

    Behavior on blobColour {
        CAnim {}
    }

    BlobGroup {
        id: blobGroup

        smoothing: root.Tokens.rounding.medium
        color: root.blobColour
    }

    BlobInvertedRect {
        anchors.fill: parent
        group: blobGroup
        opacity: root.blobColour.a
        radius: Tokens.rounding.large
        borderLeft: pages.x - Tokens.padding.small
        borderRight: Tokens.padding.medium
        borderTop: Tokens.padding.medium
        borderBottom: Tokens.padding.medium
    }

    NavPane {
        id: navPane

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large

        nState: nState
        width: root.navPaneWidth()

        onPageSelected: root.activePane = 1

        onSearchResultSelected: (entry) => {
            root.navigatingFromSearch = true;
            root.activePane = 1;
            navPane.clearSelection();
            pages.selectEntry(entry);
            root.navigatingFromSearch = false;
        }
    }

    Pages {
        id: pages

        anchors.left: navPane.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.leftMargin: Tokens.padding.large
        anchors.topMargin: navPane.anchors.margins
        anchors.bottomMargin: navPane.anchors.margins
        anchors.rightMargin: navPane.anchors.margins

        nState: nState
    }

    DisplayRevertDialog {
        id: displayRevertDialog
    }

    Connections {
        target: Displays

        function onAwaitingKeepChanged(): void {
            if (Displays.awaitingKeep)
                displayRevertDialog.open();
            else
                displayRevertDialog.close();
        }
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        onWheel: event => {
            if (root.scrollCurrentPage(event))
                event.accepted = true;
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.BackButton | Qt.ExtraButton1
        preventStealing: true

        onPressed: mouse => {
            WindowFactory.goBack();
            mouse.accepted = true;
        }
    }

    TapHandler {
        id: outsideTapHandler

        enabled: navPane.isSearchActive

        onPressedChanged: {
            if (pressed && !navPane.isInsideSearchRegion(root, point.position.x, point.position.y))
                root.clearSearchFocus();
        }

        onTapped: (eventPoint, button) => {
            if (!navPane.isInsideSearchRegion(root, eventPoint.position.x, eventPoint.position.y))
                root.clearSearchFocus();
        }
    }

    Shortcut {
        sequence: "/"
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: false

        onActivated: root.focusSearchBar()
    }

    Shortcut {
        sequences: ["Up", "k"]
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: true

        onActivated: root.moveUp()
    }

    Shortcut {
        sequences: ["Down", "j"]
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: true

        onActivated: root.moveDown()
    }

    TapHandler {
        parent: navPane

        onTapped: {
            root.activePane = 0;
            pages.clearSelection();
        }
    }

    TapHandler {
        parent: pages

        onTapped: {
            root.activePane = 1;
            navPane.clearSelection();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: false

        onActivated: {
            if (pages.handleEscape())
                return;
            if (root.nState.hasOpenPages)
                WindowFactory.goBack();
            else if (root.activePane === 1)
                root.leaveContent();
            else
                root.requestClose();
        }
    }

    Shortcut {
        sequence: "Backspace"
        enabled: root.windowActive && !root.hasActiveInputField && (root.nState.hasOpenPages || root.activePane > 0)
        autoRepeat: false

        onActivated: {
            if (pages.handleEscape())
                return;
            if (root.nState.hasOpenPages)
                WindowFactory.goBack();
            else if (root.activePane === 1)
                root.leaveContent();
        }
    }

    Shortcut {
        sequence: "Delete"
        enabled: root.windowActive && !root.hasActiveInputField && root.activePane === 1
        autoRepeat: false

        onActivated: {
            if (pages.handleDelete())
                return;
        }
    }

    Shortcut {
        sequences: ["Left", "h"]
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: true

        onActivated: root.goLeft()
    }

    Shortcut {
        sequences: ["Return", "Enter"]
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: false

        onActivated: root.activateSelected()
    }

    Shortcut {
        sequences: ["Right", "l"]
        enabled: root.windowActive && !root.hasActiveInputField
        autoRepeat: true

        onActivated: root.goRight()
    }
}
