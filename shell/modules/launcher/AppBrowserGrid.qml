pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtCore
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.launcher.items
import qs.modules.launcher.services

Item {
    id: root

    required property DrawerVisibilities visibilities
    required property real maxWidth

    property string currentCategory: "favorites"
    property bool sidebarFocused: false
    property var visibleCategories: []

    readonly property string sortMode: sortSettings.sortMode
    readonly property var currentItem: grid.currentItem
    readonly property int count: grid.count

    readonly property int padding: Tokens.padding.large
    readonly property int sidebarWidth: Tokens.sizes.launcher.browseSidebarWidth
    readonly property int tileCellWidth: Tokens.sizes.launcher.browseTileWidth + Tokens.spacing.medium
    readonly property int tileCellHeight: Tokens.sizes.launcher.browseTileHeight + Tokens.spacing.medium

    readonly property int columns: Math.max(1, Math.floor((root.implicitWidth - root.sidebarWidth - root.padding * 2 - Tokens.spacing.medium) / root.tileCellWidth))
    readonly property int rows: Math.ceil(root.count / root.columns)

    readonly property int maxVisibleRows: 4
    readonly property int visibleRows: root.currentCategory === "favorites" ? root.rows : Math.min(root.rows, root.maxVisibleRows)

    readonly property Item gridItem: grid
    readonly property bool canReorder: root.currentCategory === "favorites" && grid.count > 1
    property int dragFromIndex: -1
    property int dragToIndex: -1
    readonly property bool reordering: root.dragFromIndex >= 0
    property bool justReordered: false

    function sameItems(a: var, b: var): bool {
        if (a === b)
            return true;
        if (a.length !== b.length)
            return false;
        for (let i = 0; i < a.length; i++)
            if (a[i] !== b[i])
                return false;
        return true;
    }

    function sortedApps(list: var): var {
        if (!list || !list.length)
            return list;
        if (Style.launcherStyle !== "modern")
            return list;
        if (sortSettings.sortMode !== "alpha")
            return list;
        if (root.currentCategory === "favorites")
            return list;
        const items = Array.from(list);
        const favourites = GlobalConfig.launcher.favouriteApps ?? [];
        const isFavourite = app => Boolean(app?.id) && Strings.testRegexList(favourites, app.id);
        const byName = (a, b) => (a?.name ?? "").localeCompare(b?.name ?? "", undefined, { sensitivity: "base" });
        return items.filter(a => isFavourite(a)).concat(items.filter(a => !isFavourite(a)).sort(byName));
    }

    function setSortMode(mode: string): void {
        if (sortSettings.sortMode === mode)
            return;
        sortSettings.sortMode = mode;
        root.refresh();
        grid.currentIndex = grid.count > 0 ? 0 : -1;
    }

    function refresh(): void {
        const all = Apps.allApps();
        const nextCategories = Categories.visibleCategories(all);
        const nextApps = root.sortedApps(Categories.appsFor(root.currentCategory, all));
        if (!sameItems(root.visibleCategories, nextCategories))
            root.visibleCategories = nextCategories;
        if (!sameItems(gridModel.values, nextApps))
            gridModel.values = nextApps;
    }

    function launch(app): void {
        Apps.launch(app);
        root.visibilities.launcher = false;
    }

    function selectTile(index: int): void {
        grid.currentIndex = index;
    }

    function selectCategory(id: string): void {
        root.currentCategory = id;
        root.sidebarFocused = false;
        const idx = root.visibleCategories.findIndex(d => d.id === id);
        sidebar.currentIndex = Math.max(0, idx);
        root.refresh();
        grid.currentIndex = grid.count > 0 ? 0 : -1;
    }

    function incrementCurrentIndex(): void {
        if (root.sidebarFocused)
            sidebar.incrementCurrentIndex();
        else
            grid.moveCurrentIndexDown();
    }

    function decrementCurrentIndex(): void {
        if (root.sidebarFocused)
            sidebar.decrementCurrentIndex();
        else
            grid.moveCurrentIndexUp();
    }

    function moveLeft(): void {
        if (root.sidebarFocused)
            return;
        const before = grid.currentIndex;
        grid.moveCurrentIndexLeft();
        if (grid.currentIndex === before)
            root.sidebarFocused = true;
    }

    function moveRight(): void {
        if (root.sidebarFocused)
            root.selectCategory(sidebar.currentItem?.modelData?.id ?? "favorites");
        else
            grid.moveCurrentIndexRight();
    }

    function toggleFocus(): void {
        if (root.sidebarFocused)
            root.selectCategory(sidebar.currentItem?.modelData?.id ?? "favorites");
        else
            root.sidebarFocused = true;
    }

    function activateCurrent(): void {
        if (root.sidebarFocused)
            root.selectCategory(sidebar.currentItem?.modelData?.id ?? "favorites");
        else if (grid.currentItem?.modelData)
            root.launch(grid.currentItem.modelData);
    }

    function openContextMenu(app: DesktopEntry, targetItem: Item): void {
        contextMenu.openFor(app, targetItem);
    }

    function beginReorder(index: int): void {
        if (!root.canReorder)
            return;
        root.dragFromIndex = index;
        root.dragToIndex = index;
    }

    function updateReorder(point: point): void {
        if (!root.reordering)
            return;
        const index = grid.indexAt(point.x, point.y);
        root.dragToIndex = index < 0 ? grid.count - 1 : index;
    }

    function endReorder(): void {
        if (!root.reordering)
            return;
        const from = root.dragFromIndex;
        const to = root.dragToIndex;
        root.dragFromIndex = -1;
        root.dragToIndex = -1;
        root.justReordered = true;
        Qt.callLater(() => root.justReordered = false);
        if (from < 0 || to < 0 || from === to)
            return;

        const values = Array.from(gridModel.values);
        if (from >= values.length || to >= values.length)
            return;
        const moved = values.splice(from, 1)[0];
        values.splice(to, 0, moved);

        const entries = Array.from(GlobalConfig.launcher.favouriteApps ?? []);
        const pinned = values.map(a => a.id).filter(id => entries.includes(id));
        GlobalConfig.launcher.favouriteApps = [...pinned, ...entries.filter(e => Strings.isRegex(e))];
        root.refresh();
    }

    implicitWidth: Math.min(Tokens.sizes.launcher.browseWidth, root.maxWidth)
    implicitHeight: root.padding * 2 + (root.count === 0 ? root.tileCellHeight * 2 : root.visibleRows * root.tileCellHeight)

    Component.onCompleted: {
        root.refresh();
        grid.currentIndex = grid.count > 0 ? 0 : -1;
        sidebar.currentIndex = 0;
    }

    Connections {
        function onListChanged(): void {
            root.refresh();
        }

        target: Apps
    }

    Connections {
        function onFavouriteAppsChanged(): void {
            root.refresh();
        }

        function onHiddenAppsChanged(): void {
            root.refresh();
        }

        target: GlobalConfig.launcher
    }

    Connections {
        function onLauncherStyleChanged(): void {
            root.refresh();
        }

        target: Style
    }

    Settings {
        id: sortSettings

        property string sortMode: "most-used"

        category: "Launcher"
    }

    AppContextMenu {
        id: contextMenu

        attachTo: root
        visibilities: root.visibilities
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        anchors.bottomMargin: root.padding
        // The profile picture hangs over the top of the card, so the grid keeps
        // less breathing room above the first row.
        anchors.topMargin: Math.max(0, root.padding - 12)
        spacing: Tokens.spacing.medium

        Item {
            Layout.preferredWidth: root.sidebarWidth
            Layout.fillHeight: true

            ListView {
                id: sidebar

                anchors.fill: parent

                model: root.visibleCategories
                spacing: Tokens.spacing.extraSmall
                clip: true

                currentIndex: 0
                highlightFollowsCurrentItem: false
                highlight: Item {}

                delegate: CategoryButton {
                    width: parent?.width ?? 0
                    selected: sidebar.currentIndex === index
                    onClicked: root.selectCategory(modelData.id)
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            GridView {
                id: grid

                anchors.fill: parent

                model: ScriptModel {
                    id: gridModel

                    values: []
                    onValuesChanged: grid.currentIndex = grid.count > 0 ? 0 : -1
                }

                cellWidth: root.tileCellWidth
                cellHeight: root.tileCellHeight
                clip: true

                currentIndex: -1
                highlightFollowsCurrentItem: false
                cacheBuffer: root.tileCellHeight * 4

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: grid
                }

                delegate: AppTile {
                    browser: root
                    selected: grid.currentIndex === index
                    reorderable: root.canReorder
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: Tokens.spacing.medium
                visible: grid.count === 0

                MaterialIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "apps"
                    color: Colours.palette.m3outline
                    fontStyle: Tokens.font.icon.extraLarge
                }

                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: qsTr("No apps in this category")
                    color: Colours.palette.m3outline
                    font: Tokens.font.body.builders.large.weight(Font.Medium).build()
                }
            }
        }
    }
}
