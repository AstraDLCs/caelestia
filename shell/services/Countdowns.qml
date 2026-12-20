pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    property var items: []
    property bool adding
    readonly property bool composing: adding || WorldClocks.adding || Chrono.popoutPinned

    readonly property string todayKey: Time.format("yyyy-MM-dd")
    readonly property var upcoming: items.filter(c => c.date >= todayKey).sort((a, b) => a.date.localeCompare(b.date))
    readonly property var byDate: {
        const map = {};
        for (const c of upcoming)
            if (map[c.date] === undefined)
                map[c.date] = c.name;
        return map;
    }

    function add(name: string, dateKey: string): void {
        name = name.trim();
        if (!name || dateKey < todayKey)
            return;
        Chrono.markHint("day");
        items = [...items, {
                id: Date.now().toString(36),
                name: name,
                date: dateKey,
                created: Date.now()
            }];
        save();
    }

    function remove(id: string): void {
        items = items.filter(c => c.id !== id);
        save();
    }

    function daysUntil(dateKey: string): int {
        const now = new Date();
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        return Math.round((new Date(dateKey + "T00:00:00") - today) / 86400000);
    }

    function progress(c: var): real {
        const end = new Date(c.date + "T00:00:00").getTime();
        const span = end - c.created;
        return span <= 0 ? 1 : Math.max(0, Math.min(1, (Date.now() - c.created) / span));
    }

    function prune(): void {
        const kept = items.filter(c => c.date >= todayKey);
        if (kept.length !== items.length) {
            items = kept;
            save();
        }
    }

    function save(): void {
        storage.setText(JSON.stringify(items));
    }

    onTodayKeyChanged: prune()

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/countdowns.json`
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.items = Array.isArray(d) ? d : [];
            } catch (e) {}
            root.prune();
        }
    }
}
