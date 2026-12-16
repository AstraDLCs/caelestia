import QtQuick
import QtTest
import "../../../shell/modules/launcher/services/switcherModel.js" as Switcher

TestCase {
    name: "WindowSwitcherModel"

    function window(address, app, title, firstSeen, extras) {
        return Object.assign({
            address, appKey: Switcher.appKey(app), appName: app,
            class: app, iconName: app, title, desktopName: "Work",
            monitor: "DP-1", firstSeen
        }, extras || {});
    }

    function options(extras) {
        return Object.assign({ showMinimized: true, showFullscreen: true, allScreens: true }, extras || {});
    }

    function keys(entries) {
        return entries.map(entry => entry.key);
    }

    function test_gridFitsBeforeScrolling_data() {
        return [
            { tag: "desktop", count: 24, width: 2500, height: 1300, preferred: 300, compact: false },
            { tag: "laptop", count: 24, width: 1300, height: 800, preferred: 300, compact: false },
            { tag: "portrait", count: 13, width: 650, height: 1200, preferred: 300, compact: false },
            { tag: "icons", count: 72, width: 1200, height: 700, preferred: 96, compact: true }
        ];
    }

    function test_gridFitsBeforeScrolling(data) {
        const grid = Switcher.gridLayout(data.count, data.width, data.height, 12, data.preferred, data.compact, 0, data.compact ? 88 : 96);
        verify(grid.width <= data.width);
        verify(grid.height <= data.height);
        verify(Math.ceil(data.count / grid.columns) * grid.cellHeight <= grid.height);
        compare(grid.width, grid.columns * grid.cellWidth);
        verify(grid.cellWidth - 12 <= data.preferred);
        if (data.tag === "desktop")
            compare(grid.cellWidth - 12, data.preferred);
    }

    function test_gridRespectsColumnsAndScrollsOnlyAtTheMinimumSize() {
        const manual = Switcher.gridLayout(12, 1800, 900, 12, 300, false, 3, 96);
        compare(manual.columns, 3);
        compare(manual.cellWidth, 312);
        const overflow = Switcher.gridLayout(100, 1200, 800, 12, 300, false, 0, 96);
        compare(overflow.columns, 6);
        compare(overflow.cellWidth - 12, 176);
        verify(overflow.height <= 800);
        verify(overflow.height < Math.ceil(100 / overflow.columns) * overflow.cellHeight);
        const single = Switcher.gridLayout(1, 150, 100, 12, 300, false, 4, 96);
        compare(single.columns, 1);
        verify(single.width <= 150 && single.height <= 100);
    }

    function test_compactActionsStayInsideTile() {
        const dense = Switcher.gridLayout(100, 1200, 700, 12, 96, true, 0, 88);
        compare(dense.cellWidth - 12, 88);
        const small = Switcher.gridLayout(24, 700, 400, 12, 48, true, 0, 88);
        compare(small.cellWidth - 12, 88);
        const hidden = Switcher.gridLayout(24, 700, 400, 12, 48, true, 0, 0);
        compare(hidden.cellWidth - 12, 48);
    }

    function test_scaledTitlesAndControlsFitAtMinimumPreviewScale() {
        const grid = Switcher.gridLayout(7, 1200, 700, 12, 150, false, 0, 96, 104);
        verify(grid.cellHeight - 12 >= 104);
        verify(grid.width <= 1200 && grid.height <= 700);
        const icons = Switcher.gridLayout(7, 1200, 700, 12, 48, true, 0, 88, 112);
        compare(icons.cellHeight - 12, 112);
        verify(icons.width <= 1200 && icons.height <= 700);
    }

    function test_recentGridOrder() {
        for (const count of [2, 3, 4, 6, 12, 24]) {
            const windows = Array.from({ length: count }, (_, i) =>
                window(String(i), "App" + i, "Same title", count - i, { fullscreen: i === 0 }));
            const config = options({ order: "recent" });
            const context = { scope: "windows", address: "0" };
            const rows = Switcher.project(windows, config, context, "", null);
            compare(rows.map(row => row.address), windows.map(w => w.address), "window count " + count);
            const next = rows[Switcher.indexAfter(rows, rows.findIndex(row => row.active), 1)];
            compare(next.address, "1");
            const switched = [windows[1], windows[0], ...windows.slice(2)];
            const back = Switcher.project(switched, config, { scope: "windows", address: next.address }, "", null);
            compare(back[1].address, "0");
            context.order = new Map(rows.map((row, i) => [row.key, i]));
            compare(keys(Switcher.project(switched, config, context, "", null)), keys(rows));
        }
    }

    function test_recentOrderWithinTies() {
        const windows = Array.from({ length: 10 }, (_, i) =>
            window(String(i), "Editor", "Document", 10 - i, { minimized: i % 2 === 1 }));
        const context = { scope: "windows" };
        for (const order of ["recent", "title", "app"]) {
            const rows = Switcher.project(windows, options({ order, minimizedLast: true }), context, "", null);
            compare(rows.map(row => row.address), ["0", "2", "4", "6", "8", "1", "3", "5", "7", "9"]);
        }
    }

    function test_searchChoosesMatchingGroupMember() {
        const windows = [
            window("recent", "org.example.Editor.desktop", "Notes", 2),
            window("old", "org.example.editor", "Release checklist", 1),
            window("terminal", "Terminal", "Release", 3)
        ];
        const context = { scope: "applications", address: "recent" };
        const grouped = Switcher.project(windows, options(), context, "", null);
        compare(keys(grouped), ["app:org.example.editor", "app:terminal"]);
        compare(grouped[0].address, "recent");
        compare(grouped[0].windowCount, 2);
        verify(grouped[0].active);
        const matches = Switcher.project(windows, options(), context, "release checklist", null);
        compare(keys(matches), ["app:org.example.editor"]);
        compare(matches[0].address, "old");
    }

    function test_currentAppAndWorkspaceFilters() {
        const windows = [
            window("one", "Editor", "Main", 1),
            window("two", "Editor", "Second output", 2, { monitor: "DP-2" }),
            window("three", "Editor", "Other desktop", 3),
            window("four", "Browser", "Open tab", 4)
        ];
        const context = { scope: "currentApp", appKey: "editor", output: "DP-1" };
        const matches = Switcher.project(windows, options({ allScreens: false }), context, "", new Set(["one", "two", "four"]));
        compare(keys(matches), ["window:one"]);
    }

    function test_exclusionsAndWindowStates() {
        const windows = [
            window("hidden", "Browser", "Minimized", 3, { minimized: true }),
            window("excluded", "Editor", "Main", 2),
            window("full", "Game", "Fullscreen", 1, { fullscreen: true }),
            window("visible", "Terminal", "Normal", 4)
        ];
        const context = { scope: "windows" };
        const matches = Switcher.project(windows, options({ excludedApps: ["editor.desktop"], showFullscreen: false, minimizedLast: true }), context, "", null);
        compare(keys(matches), ["window:visible", "window:hidden"]);
        compare(keys(Switcher.project(windows, options({ showMinimized: false }), context, "", null)),
            ["window:excluded", "window:full", "window:visible"]);
    }

    function test_previousWindowSurvivesIntermediateFocus() {
        const windows = [window("3", "Terminal", "A", 3), window("1", "Editor", "C", 1), window("2", "Browser", "B", 2)];
        const ordered = Switcher.recentFirst(windows, "2", "1");
        compare(ordered.map(w => w.address), ["2", "1", "3"]);
        compare(windows.map(w => w.address), ["3", "1", "2"]);
        compare(Switcher.recentFirst(ordered, "3", "").map(w => w.address), ["3", "2", "1"]);
        compare(Switcher.recentFirst(windows, "2", "closed").map(w => w.address), ["2", "3", "1"]);
        const byTitle = Switcher.project(ordered, options({ order: "title" }), { scope: "windows" }, "", null);
        compare(keys(byTitle), ["window:3", "window:2", "window:1"]);
    }

    function test_quickTapWindow() {
        const now = 1000;
        verify(Switcher.isQuickTap(new Map([["alt", 900]]), ["alt"], now));
        verify(!Switcher.isQuickTap(new Map([["alt", 750]]), ["alt"], now));
        verify(!Switcher.isQuickTap(new Map(), ["alt"], now));
        verify(Switcher.isQuickTap(new Map([["ctrl", 900], ["alt", 0]]), ["ctrl", "alt"], now));
    }

    function test_pendingSwitchLifecycle() {
        const windows = [window("a", "A", "One", 1), window("b", "B", "Two", 2), window("c", "C", "Three", 3)];
        const pending = Switcher.pendingSwitchFor("a", "b", "b", windows);
        compare(pending.from, "a");
        compare(pending.to, "b");
        compare(Switcher.pendingSwitchFor("a", "a", "b", windows), null);
        compare(Switcher.pendingSwitchFor("a", "b", "", windows), null);
        compare(Switcher.pendingSwitchFor("a", "b", "b", [windows[0]]), null);

        const resolved = Switcher.resolvePendingSwitch(pending, "b", windows);
        compare(resolved.active.address, "b");
        compare(resolved.previous, "a");
        compare(Switcher.resolvePendingSwitch(pending, "", windows), null);
        compare(Switcher.resolvePendingSwitch(pending, "b", [windows[0]]), null);

        compare(Switcher.settledPrevious(pending, "b"), "a");
        compare(Switcher.settledPrevious(pending, "c"), "");
        compare(Switcher.pendingAfterActiveChange(pending, "a", "b", windows), pending);
        compare(Switcher.pendingAfterActiveChange(pending, "c", "b", windows), pending);
        compare(Switcher.pendingAfterActiveChange(pending, "b", "b", windows), null);
        compare(Switcher.pendingAfterActiveChange(pending, "a", "", windows), null);
        compare(Switcher.pendingAfterActiveChange(pending, "a", "b", [windows[0]]), null);
    }

    function test_pendingAnchorOrdersCatalogue() {
        const windows = [window("c", "C", "Three", 3), window("a", "A", "One", 1), window("b", "B", "Two", 2)];
        const anchor = { active: "b", previous: "a" };
        compare(Switcher.anchored(windows, anchor).map(w => w.address), ["b", "a", "c"]);
        compare(Switcher.anchored(windows, null).map(w => w.address), ["c", "a", "b"]);
    }

    function test_frozenOrderAndSelectionAfterRemoval() {
        const windows = [window("first", "Editor", "Z", 1), window("second", "Editor", "A", 2)];
        const config = options({ order: "title" });
        const context = { scope: "windows" };
        const initial = Switcher.project(windows, config, context, "", null);
        compare(keys(initial), ["window:second", "window:first"]);
        context.order = new Map(initial.map((entry, index) => [entry.key, index]));
        windows[1].title = "ZZ";
        const updated = Switcher.project(windows, config, context, "", null);
        compare(keys(updated), keys(initial));
        compare(Switcher.selectionAfter(updated, "window:first", 0), 1);
        compare(Switcher.selectionAfter(updated.slice(1), "window:second", 0), 0);
        compare(Switcher.selectionAfter([], "window:second", 0), -1);
        compare(Switcher.indexAfter(updated, 0, -1), 1);
    }

    function test_heldModifiers() {
        compare(Switcher.modifiers("Alt+Shift+Tab"), ["alt"]);
        compare(Switcher.modifiers("Ctrl+Meta+F8"), ["ctrl", "meta"]);
        compare(Switcher.modifiers("Shift+F8"), ["shift"]);
        compare(Switcher.modifiers("F8"), []);
        compare(Switcher.holdModifiers("Alt+Tab", () => false), ["alt"]);
        compare(Switcher.holdModifiers("Alt+Tab;Meta+Tab", key => key === "meta"), ["meta"]);
        compare(Switcher.holdModifiers("F8", () => false), []);
    }
}
