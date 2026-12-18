pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

QtObject {
    readonly property string assetDir: "../../assets/whatsnew/"

    readonly property var list: [
        {
            "id": "desktop_create_new",
            "revision": 107,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "new",
            "icon": "create_new_folder",
            "title": qsTr("Create Files on the Desktop"),
            "description": qsTr("Right-click the desktop to make a new folder or spin up a file straight from your templates.")
        },
        {
            "id": "cursor_per_mode",
            "revision": 108,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "new",
            "icon": "mouse",
            "title": qsTr("Light and Dark Cursors"),
            "settingsPage": "appearance",
            "settingsSubPage": "cursor",
            "description": qsTr("Pair separate pointer themes with light and dark mode on the new Cursor page with live previews.")
        },
        {
            "id": "bar_media_popout",
            "revision": 109,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "music_note",
            "title": qsTr("Redesigned Bar Media Player"),
            "settingsPage": "panels",
            "settingsSubPage": "barMedia",
            "description": qsTr("Track playback on a crisp vinyl progress ring, stack it vertically, or open the new media popout.")
        },
        {
            "id": "unified_dock",
            "revision": 110,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "dock_to_bottom",
            "title": qsTr("Dock Addons"),
            "settingsPage": "panels",
            "settingsSubPage": "dockPanel",
            "description": qsTr("Magnify icons under your cursor, track windows across every monitor, and sync pins with the bar's dock.")
        },
        {
            "id": "dashboard_clock_updates",
            "revision": 111,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "dashboard",
            "title": qsTr("Richer Dashboard and Clock Popout"),
            "settingsPage": "panels",
            "settingsSubPage": "dashboard",
            "description": qsTr("Check hourly weather, markdown notes, live telemetry, and player visuals in the dashboard, plus timers on the bar.")
        },
        {
            "id": "crash_recovery",
            "revision": 112,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "new",
            "icon": "health_and_safety",
            "title": qsTr("Automatic Shell Recovery"),
            "settingsPage": "system",
            "settingsSubPage": "shellHealth",
            "description": qsTr("Crash loops disable broken plugins or roll back bad updates, with full diagnostics on Shell health.")
        },
        {
            "id": "updates_and_plugins",
            "revision": 113,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "system_update",
            "title": qsTr("Redesigned Updates and Plugin Store"),
            "settingsPage": "plugins",
            "settingsSubPage": "plugins",
            "description": qsTr("Browse plugins by category in a new card catalog, read PR update digests, and roll back builds in one click.")
        },
        {
            "id": "nexus_redesign",
            "revision": 114,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "featured": true,
            "icon": "settings",
            "title": qsTr("Rebuilt Nexus Settings"),
            "settingsPage": "appearance",
            "description": qsTr("Navigate a sharper Settings app built around one unified list, grouped rows, and KDE controls.")
        },
        {
            "id": "multi_monitor_controls",
            "revision": 115,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "new",
            "icon": "display_settings",
            "title": qsTr("Multi-Monitor Layout Controls"),
            "settingsPage": "connections",
            "settingsSubPage": "displays",
            "description": qsTr("Identify screens, switch projection modes, remember window placement, and pick which monitor shows your lock screen.")
        },
        {
            "id": "window_switcher",
            "revision": 116,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "view_array",
            "title": qsTr("Window Switcher Addons"),
            "settingsPage": "panels",
            "settingsSubPage": "tabSwitcher",
            "description": qsTr("Filter open windows and apps inside Alt+Tab with adaptive layouts and custom keybinds.")
        },
        {
            "id": "performance_overhaul",
            "revision": 117,
            "version": "3.0.0",
            "date": "2026-12-16",
            "category": "improved",
            "icon": "bolt",
            "title": qsTr("Performance Improvements"),
            "description": qsTr("Drawers unload during gameplay and idle effects sleep to cut RAM and VRAM use.")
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
