pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services
import "filter.js" as Filter

Item {
    id: root

    property var popouts: null
    property real scaleOffset: 0
    property real fontScale: 1
    property bool _isSidebarOpen: false

    readonly property int padding: Tokens.padding.small
    readonly property int listMaxHeight: 340
    readonly property int rowHeight: Tokens.sizes.launcher.itemHeight
    readonly property var entries: Clipboard.getSortedItems()
    readonly property var filtered: Filter.filterEntries(root.entries, search.text)
    readonly property bool listEmpty: root.filtered.length === 0
    readonly property bool clipboardUnavailable: !Clipboard.available
    readonly property real bodyHeight: Math.max(root.rowHeight, Math.min(root.listMaxHeight, list.contentHeight))

    property bool clearArmed: false

    function close(): void {
        if (root.popouts)
            root.popouts.hasCurrent = false;
    }

    function activateCurrent(): void {
        const item = list.currentItem;
        if (item && typeof item.activate === "function")
            item.activate();
    }

    function clearHistory(): void {
        if (GlobalConfig.launcher.confirmClearClipboard && !root.clearArmed) {
            root.clearArmed = true;
            clearTimer.restart();
            return;
        }

        clearTimer.stop();
        root.clearArmed = false;
        Clipboard.clearHistory();
    }

    implicitWidth: Math.round(Tokens.sizes.launcher.itemWidth * 0.9)
    implicitHeight: root.padding * 2 + header.implicitHeight + Tokens.spacing.small + root.bodyHeight

    Component.onCompleted: {
        Clipboard.reload();
        search.forceActiveFocus();
        keyboardRetry.restart();
    }

    Connections {
        function onHasCurrentChanged(): void {
            if (root.popouts?.hasCurrent && root.popouts?.currentName === "clipboard") {
                Clipboard.reload();
                search.forceActiveFocus();
                keyboardRetry.restart();
            }
        }

        target: root.popouts
    }

    Connections {
        function onActiveChanged(): void {
            if (root.Window.window?.active && root.popouts?.hasCurrent && root.popouts?.currentName === "clipboard")
                keyboardRetry.restart();
        }

        target: root.Window.window
    }

    Timer {
        id: keyboardRetry

        interval: 60

        onTriggered: {
            if (root.popouts?.hasCurrent && root.popouts?.currentName === "clipboard" && !search.activeFocus)
                search.forceActiveFocus();
        }
    }

    Timer {
        id: clearTimer

        interval: 4000

        onTriggered: root.clearArmed = false
    }

    StyledRect {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.padding
        color: Colours.layer(Colours.palette.m3surfaceContainer, 2)
        radius: Tokens.rounding.full
        implicitHeight: Math.max(searchIcon.implicitHeight, search.implicitHeight, clearButton.height)

        MaterialIcon {
            id: searchIcon

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Tokens.padding.medium
            text: "content_paste_search"
            color: Colours.palette.m3onSurfaceVariant
        }

        StyledTextField {
            id: search

            anchors.left: searchIcon.right
            anchors.right: clearButton.left
            anchors.leftMargin: Tokens.spacing.small
            anchors.rightMargin: Tokens.spacing.small
            topPadding: Tokens.padding.medium
            bottomPadding: Tokens.padding.medium
            placeholderText: qsTr("Search clipboard history")

            onAccepted: root.activateCurrent()

            Keys.onUpPressed: {
                if (list.count > 0)
                    list.currentIndex = Math.max(0, list.currentIndex - 1);
            }
            Keys.onDownPressed: {
                if (list.count > 0)
                    list.currentIndex = Math.min(list.count - 1, list.currentIndex + 1);
            }
            Keys.onEscapePressed: root.close()
        }

        StateLayer {
            id: clearButton

            anchors.fill: undefined
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Tokens.spacing.small
            width: 36
            height: 36
            radius: Tokens.rounding.full
            disabled: root.clipboardUnavailable || root.entries.length === 0
            opacity: root.clipboardUnavailable || root.entries.length === 0 ? 0.4 : 1

            onClicked: root.clearHistory()

            MaterialIcon {
                anchors.centerIn: parent
                text: root.clearArmed ? "delete_forever" : "delete_sweep"
                color: root.clearArmed ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
            }
        }
    }

    Item {
        id: body

        anchors.top: header.bottom
        anchors.topMargin: Tokens.spacing.small
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.padding
        implicitHeight: root.bodyHeight

        ListView {
            id: list

            anchors.fill: parent
            clip: true
            model: root.filtered
            currentIndex: 0
            boundsBehavior: Flickable.StopAtBounds
            reuseItems: true
            visible: !root.listEmpty

            onCountChanged: {
                if (root.filtered.length === 0)
                    currentIndex = -1;
                else if (currentIndex < 0 || currentIndex >= count)
                    currentIndex = 0;
            }

            delegate: Item {
                id: row

                required property int index
                required property var modelData

                function activate(): void {
                    clipItem.activate();
                }

                width: list.width
                height: clipItem.implicitHeight

                Rectangle {
                    anchors.fill: parent
                    radius: Tokens.rounding.large
                    color: row.index === list.currentIndex ? Colours.layer(Colours.palette.m3surfaceContainerHigh, 2) : "transparent"
                }

                ClipItem {
                    id: clipItem

                    width: parent.width
                    modelData: row.modelData
                    list: adapter
                }
            }
        }

        StyledText {
            anchors.centerIn: parent
            width: parent.width - root.padding * 2
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.clipboardUnavailable ? qsTr("Clipboard history needs cliphist. Install it to keep a history of what you copy.") : (search.text ? qsTr("Nothing matches that search") : qsTr("The clipboard is empty"))
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.medium
            visible: root.listEmpty
        }
    }

    QtObject {
        id: adapter

        property var visibilities: ({
            set launcher(v) {
                if (!v)
                    root.close();
            }
        })
    }
}
