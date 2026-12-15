pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

QtObject {
    readonly property string assetDir: "../../assets/whatsnew/"

    readonly property var list: [
        {
            "id": "wallpaper_modes",
            "revision": 98,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "wallpaper",
            "title": qsTr("A Wallpaper for Each Screen"),
            "settingsPage": "appearance",
            "settingsSubPage": "wallpaperSettings",
            "description": qsTr("Share one wallpaper, span it across monitors, or set each screen separately. Quickshell engine only.")
        },
        {
            "id": "krunner_search",
            "revision": 99,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "search",
            "title": qsTr("KRunner in the Launcher"),
            "settingsPage": "panels",
            "settingsSubPage": "launcher",
            "description": qsTr("Files, places, web shortcuts, and unit conversions from KRunner appear in the launcher list as you type.")
        },
        {
            "id": "launcher_drag_reorder",
            "revision": 100,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "drag_indicator",
            "title": qsTr("Drag Pinned Apps Into Place"),
            "description": qsTr("Pick up a pinned app in the launcher grid, drag it where you want, and the new order sticks.")
        },
        {
            "id": "session_media_sleep",
            "revision": 101,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "power_settings_new",
            "title": qsTr("Session Menu You Can Edit"),
            "settingsPage": "services",
            "settingsSubPage": "session",
            "description": qsTr("Reorder the session entries, add your own command with a label and icon, or put an image or video in the menu.")
        },
        {
            "id": "lockscreen_transitions",
            "revision": 102,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "lock",
            "title": qsTr("A Lock Screen That Moves"),
            "settingsPage": "appearance",
            "settingsSubPage": "lockScreen",
            "description": qsTr("The password pill scales and fades in, then the side cards follow, instead of the screen cutting to black.")
        },
        {
            "id": "desktop_visualizers",
            "revision": 103,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "album",
            "title": qsTr("Music on the Wallpaper"),
            "settingsPage": "desktop",
            "settingsSubPage": "desktopAddons",
            "description": qsTr("Circular bars, a spinning vinyl record, or snowfall that reacts to music can sit on the wallpaper or a desktop widget.")
        },
        {
            "id": "clipboard_panel",
            "revision": 104,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "content_paste",
            "title": qsTr("Clipboard on Meta+V"),
            "settingsPage": "utilities",
            "settingsSubPage": "clipboard",
            "description": qsTr("Meta+V or the status pill opens clipboard history in its own panel, with search, pinned entries, and a clear button.")
        },
        {
            "id": "bar_rearrange",
            "revision": 105,
            "version": "2.8.0",
            "date": "2026-12-08",
            "icon": "widgets",
            "title": qsTr("A Bar You Can Rearrange"),
            "settingsPage": "panels",
            "settingsSubPage": "barComponents",
            "description": qsTr("Drag bar components from the library onto the bar, move them between zones, or drop one back to remove it.")
        },
        {
            "id": "crash_recovery",
            "revision": 106,
            "version": "2.8.0",
            "date": "2026-12-15",
            "icon": "health_and_safety",
            "title": qsTr("A Shell That Recovers"),
            "settingsPage": "system",
            "settingsSubPage": "shellHealth",
            "description": qsTr("Three failed starts turn plugins off and say which one broke it; a plugin that will not load is marked in its row; a crash after an update puts the previous build back. Everything it tried is on the Shell health page, with a report you can copy.")
        }
    ]

    function mediaSource(entry: var): url {
        if (!entry || !entry.mediaUrl)
            return "";
        if (entry.mediaUrl.startsWith("root:"))
            return Qt.resolvedUrl(`${Quickshell.shellDir}${entry.mediaUrl.slice("root:".length)}`);
        return Qt.resolvedUrl(`${assetDir}${entry.mediaUrl}`);
    }
}
