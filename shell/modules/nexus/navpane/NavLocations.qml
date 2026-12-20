pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services
import qs.modules.nexus
import qs.modules.nexus.common

VerticalFadeFlickable {
    id: root

    required property NexusState nState
    readonly property var categories: PageCompRegistry.categories
    readonly property var sections: categories.filter(c => !c.singlePage)
    readonly property var footer: categories.filter(c => c.singlePage)
    property int selectedIndex: 0
    property bool selectionActive: false

    // The page changed because a row was clicked; the window uses this to move
    // the keyboard focus into the content, the way a list-detail pane does.
    signal pageOpened

    function isPageCurrent(pageIdx: int, pageData: var): bool {
        if (root.nState.currentPageIdx !== pageIdx)
            return false;
        const activeKey = root.nState.activeSubPageKey;
        if (activeKey === pageData.key)
            return true;
        const subs = pageData.subPages || [];
        for (let i = 0; i < subs.length; i++) {
            if (subs[i].key === activeKey)
                return true;
        }
        return false;
    }

    function pageRows(): var {
        const rows = [];
        collect(contentColumn, rows);
        return rows;
    }

    function collect(item: var, out: var): void {
        if (!item || !item.children)
            return;

        for (let i = 0; i < item.children.length; i++) {
            const child = item.children[i];
            if (!child)
                continue;
            if (child.pageKey !== undefined && child.visible)
                out.push(child);
            else if (child.children && child.children.length > 0)
                collect(child, out);
        }
    }

    function syncSelection(): void {
        const rows = root.pageRows();
        for (let i = 0; i < rows.length; i++)
            rows[i].isSelected = root.selectionActive && i === root.selectedIndex;
        if (root.selectionActive && rows[root.selectedIndex])
            root.ensureVisible(rows[root.selectedIndex]);
    }

    function moveUp(): void {
        const rows = root.pageRows();
        if (rows.length === 0)
            return;
        root.selectionActive = true;
        root.selectedIndex = root.selectedIndex > 0 ? root.selectedIndex - 1 : rows.length - 1;
        root.syncSelection();
    }

    function moveDown(): void {
        const rows = root.pageRows();
        if (rows.length === 0)
            return;
        root.selectionActive = true;
        root.selectedIndex = root.selectedIndex < rows.length - 1 ? root.selectedIndex + 1 : 0;
        root.syncSelection();
    }

    function activateSelected(): void {
        if (!root.selectionActive)
            return;
        const rows = root.pageRows();
        const row = rows[root.selectedIndex];
        if (!row)
            return;
        root.selectionActive = false;
        root.syncSelection();
        root.nState.goToSubPage(row.pageIdx, row.pageKey);
    }

    function clearSelection(): void {
        root.selectionActive = false;
        root.syncSelection();
    }

    function selectCurrentOrFirst(): void {
        const rows = root.pageRows();
        if (rows.length === 0)
            return;
        root.selectionActive = true;
        const idx = rows.findIndex(r => r.pageIdx === root.nState.currentPageIdx && r.pageKey === root.nState.activeSubPageKey);
        root.selectedIndex = idx >= 0 ? idx : 0;
        root.syncSelection();
    }

    function ensureVisible(item: Item): void {
        if (!item)
            return;
        try {
            const pt = item.mapToItem(root.contentItem, 0, 0);
            const top = pt.y;
            const bottom = pt.y + item.height;
            if (top < root.contentY)
                root.contentY = Math.max(0, top - Tokens.padding.medium);
            else if (bottom > root.contentY + root.height)
                root.contentY = bottom - root.height + Tokens.padding.medium;
        } catch (e) {}
    }

    topMargin: 0
    bottomMargin: Tokens.padding.large
    contentHeight: contentColumn.implicitHeight
    focus: true

    Keys.onUpPressed: moveUp()
    Keys.onDownPressed: moveDown()
    Keys.onReturnPressed: activateSelected()
    Keys.onEnterPressed: activateSelected()
    Keys.onRightPressed: activateSelected()

    Connections {
        function onCurrentPageIdxChanged(): void {
            root.selectionActive = false;
            root.syncSelection();
        }

        function onActiveSubPageKeyChanged(): void {
            root.syncSelection();
        }

        target: root.nState
    }

    TapHandler {
        onTapped: {
            root.clearSelection();
            root.focus = true;
        }
    }

    ColumnLayout {
        id: contentColumn

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.large

        Repeater {
            model: root.sections

            SettingsSection {
                id: section

                required property var modelData
                required property int index

                readonly property var category: section.modelData

                Layout.fillWidth: true
                firstGroup: section.index === 0
                title: section.category.label

                Repeater {
                    model: section.category.pages

                    NavRow {
                        id: row

                        required property var modelData

                        readonly property int pageIdx: section.category.categoryIdx

                        pageKey: row.modelData.key
                        icon: row.modelData.icon
                        label: row.modelData.label
                        status: row.modelData.status
                        isCurrent: root.isPageCurrent(row.pageIdx, row.modelData)
                        enabled: row.modelData.enabled
                        opacity: row.modelData.enabled ? 1 : 0.5

                        onClicked: {
                            root.clearSelection();
                            root.nState.goToSubPage(row.pageIdx, row.pageKey);
                            root.pageOpened();
                        }
                    }
                }
            }
        }

        SettingsSection {
            Layout.fillWidth: true

            Repeater {
                model: root.footer

                NavRow {
                    id: footerRow

                    required property var modelData

                    readonly property int pageIdx: footerRow.modelData.categoryIdx
                    readonly property var page: footerRow.modelData.pages[0]

                    pageKey: footerRow.page.key
                    icon: footerRow.page.icon
                    label: footerRow.page.label
                    status: footerRow.page.status
                    isCurrent: root.nState.currentPageIdx === footerRow.pageIdx

                    onClicked: {
                        root.clearSelection();
                        root.nState.goToSubPage(footerRow.pageIdx, footerRow.pageKey);
                        root.pageOpened();
                    }
                }
            }
        }
    }
}
