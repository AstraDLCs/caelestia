pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import qs.services

QtObject {
    id: root

    readonly property string assetDir: "../../assets/whatsnew/"
    readonly property var categoryOrder: ["new", "improved", "fixed", "update"]
    readonly property var history: root.entries.slice().sort((a, b) => b.revision - a.revision)
    readonly property int unreadCount: root.entries.filter(entry => root.isUnread(entry)).length
    readonly property string latestRelease: root.history.length > 0 ? root.history[0].version : ""
    readonly property int latestCount: root.latestRelease ? root.entries.filter(entry => entry.version === root.latestRelease).length : 0
    readonly property string releaseNotesUrl: {
        const base = CUtils.version.split("-")[0] || root.latestRelease;
        return base ? `https://github.com/caelestia-kde/caelestia/releases/tag/v${base}` : "";
    }
    readonly property var heroEntry: {
        if (root.history.length === 0)
            return null;
        const latest = root.history.filter(entry => entry.version === root.latestRelease);
        const marked = latest.find(entry => entry.featured === true);
        return marked ?? latest[0] ?? null;
    }
    readonly property var hero: root.heroEntry ? root.enrich(root.heroEntry) : null
    readonly property bool heroVisible: root.heroEntry !== null && (root.activeFilter === "all" || root.categoryKey(root.heroEntry) === root.activeFilter)
    readonly property string activeFilter: root.filterKey === "all" || root.categoryCount(root.filterKey) > 0 ? root.filterKey : "all"
    readonly property string versionNumber: root.latestRelease || (CUtils.version ? String(CUtils.version).split("-")[0] : "")
    readonly property string subtitleText: {
        const parts = [];
        if (root.versionNumber)
            parts.push(qsTr("Version %1").arg(root.versionNumber));
        const date = root.releaseDate(root.latestRelease);
        if (date)
            parts.push(date);
        if (root.latestCount > 0)
            parts.push(root.latestCount === 1 ? qsTr("1 change") : qsTr("%1 changes").arg(root.latestCount));
        return parts.join(" \u00b7 ");
    }
    readonly property var groups: root.buildGroups()
    readonly property var filterModels: root.buildFilterModels()
    readonly property bool hasVisibleContent: root.heroVisible || root.groups.some(group => group.sections.length > 0)

    property var entries: []
    property var acknowledged: []
    property string filterKey: "all"

    function isUnread(entry: var): bool {
        return !root.acknowledged.includes(entry.revision);
    }

    function isVideo(url: var): bool {
        if (!url)
            return false;
        const lower = String(url).toLowerCase();
        return lower.endsWith(".mp4") || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".avi") || lower.endsWith(".mov");
    }

    function mediaSource(entry: var): url {
        if (!entry || !entry.mediaUrl)
            return "";
        const url = String(entry.mediaUrl);
        if (url.startsWith("root:"))
            return Qt.resolvedUrl(`${Quickshell.shellDir}${url.slice("root:".length)}`);
        return Qt.resolvedUrl(`${root.assetDir}${url}`);
    }

    function categoryKey(entry: var): string {
        if (!entry || !entry.category)
            return "update";
        const key = String(entry.category);
        return key === "new" || key === "improved" || key === "fixed" ? key : "update";
    }

    function categoryInfo(key: string): var {
        switch (key) {
        case "new":
            return {
                "key": "new",
                "label": qsTr("New"),
                "icon": "auto_awesome",
                "container": Colours.palette.m3primaryContainer,
                "onContainer": Colours.palette.m3onPrimaryContainer
            };
        case "improved":
            return {
                "key": "improved",
                "label": qsTr("Improved"),
                "icon": "trending_up",
                "container": Colours.palette.m3secondaryContainer,
                "onContainer": Colours.palette.m3onSecondaryContainer
            };
        case "fixed":
            return {
                "key": "fixed",
                "label": qsTr("Fixed"),
                "icon": "build_circle",
                "container": Colours.palette.m3tertiaryContainer,
                "onContainer": Colours.palette.m3onTertiaryContainer
            };
        default:
            return {
                "key": "update",
                "label": qsTr("Update"),
                "icon": "campaign",
                "container": Colours.palette.m3surfaceContainerHighest,
                "onContainer": Colours.palette.m3onSurfaceVariant
            };
        }
    }

    function categoryCount(key: string): int {
        return root.entries.filter(entry => root.categoryKey(entry) === key).length;
    }

    function enrich(entry: var): var {
        if (!entry)
            return null;
        return {
            "entry": entry,
            "info": root.categoryInfo(root.categoryKey(entry)),
            "mediaSource": root.mediaSource(entry),
            "mediaIsVideo": root.isVideo(entry.mediaUrl)
        };
    }

    function buildFilterModels(): var {
        const models = [{
            "key": "all",
            "label": qsTr("All"),
            "icon": "apps",
            "count": root.entries.length
        }];
        for (const key of root.categoryOrder) {
            const count = root.categoryCount(key);
            if (count > 0) {
                const info = root.categoryInfo(key);
                models.push({
                    "key": key,
                    "label": info.label,
                    "icon": info.icon,
                    "count": count
                });
            }
        }
        return models;
    }

    function buildGroup(version: string, isLatest: bool): var {
        const all = root.history.filter(entry => entry.version === version);
        let items = all;
        if (isLatest && root.heroEntry)
            items = items.filter(entry => entry.id !== root.heroEntry.id);
        if (root.activeFilter !== "all")
            items = items.filter(entry => root.categoryKey(entry) === root.activeFilter);
        const sections = [];
        for (const key of root.categoryOrder) {
            const entries = items.filter(entry => root.categoryKey(entry) === key).map(entry => root.enrich(entry));
            if (entries.length > 0)
                sections.push({
                    "key": key,
                    "info": root.categoryInfo(key),
                    "entries": entries
                });
        }
        return {
            "version": version,
            "date": root.releaseDate(version),
            "count": all.length,
            "sections": sections
        };
    }

    function buildGroups(): var {
        const versions = [];
        for (const entry of root.history) {
            if (!versions.includes(entry.version))
                versions.push(entry.version);
        }
        return versions.map((version, idx) => root.buildGroup(version, idx === 0));
    }

    function releaseDate(version: var): string {
        for (const entry of root.entries) {
            if (entry.version !== version || !entry.date)
                continue;
            const parts = String(entry.date).split("-");
            if (parts.length !== 3)
                return String(entry.date);
            return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])).toLocaleDateString(Time.locale, "d MMM yyyy");
        }
        return "";
    }
}
