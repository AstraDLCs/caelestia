pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    property var days: ({})
    property int cycles: 0

    readonly property string todayKey: Time.format("yyyy-MM-dd")
    readonly property var today: days[todayKey] ?? {
        sessions: 0,
        minutes: 0
    }

    readonly property int totalSessions: {
        let n = 0;
        for (const k in days)
            n += days[k].sessions;
        return n;
    }
    readonly property int totalMinutes: {
        let n = 0;
        for (const k in days)
            n += days[k].minutes;
        return n;
    }

    readonly property int streak: {
        void todayKey;
        const d = new Date();
        if (!days[Qt.formatDate(d, "yyyy-MM-dd")])
            d.setDate(d.getDate() - 1);
        let n = 0;
        while (days[Qt.formatDate(d, "yyyy-MM-dd")]?.sessions > 0) {
            n++;
            d.setDate(d.getDate() - 1);
        }
        return n;
    }

    readonly property int bestStreak: {
        const keys = Object.keys(days).filter(k => days[k].sessions > 0).sort();
        let best = 0, run = 0, prev = null;
        for (const k of keys) {
            const d = new Date(k + "T00:00:00");
            run = prev && Math.round((d - prev) / 86400000) === 1 ? run + 1 : 1;
            best = Math.max(best, run);
            prev = d;
        }
        return best;
    }

    readonly property var week: {
        void todayKey;
        const out = [];
        const d = new Date();
        d.setDate(d.getDate() - 6);
        for (let i = 0; i < 7; i++) {
            const key = Qt.formatDate(d, "yyyy-MM-dd");
            out.push({
                key: key,
                label: Qt.locale().dayName(d.getDay() || 7, Locale.NarrowFormat),
                minutes: days[key]?.minutes ?? 0,
                sessions: days[key]?.sessions ?? 0,
                today: key === todayKey
            });
            d.setDate(d.getDate() + 1);
        }
        return out;
    }

    function recordFocus(minutes: real): void {
        const d = Object.assign({}, days);
        const cur = d[todayKey] ?? {
            sessions: 0,
            minutes: 0
        };
        d[todayKey] = {
            sessions: cur.sessions + 1,
            minutes: Math.round(cur.minutes + minutes)
        };
        days = d;
        save();
    }

    function recordCycle(): void {
        cycles += 1;
        save();
    }

    function save(): void {
        const cutoff = new Date();
        cutoff.setDate(cutoff.getDate() - 400);
        const min = Qt.formatDate(cutoff, "yyyy-MM-dd");
        const kept = {};
        for (const k in days)
            if (k >= min)
                kept[k] = days[k];
        storage.setText(JSON.stringify({
            days: kept,
            cycles: cycles
        }));
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/focus-stats.json`
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.days = d.days ?? {};
                root.cycles = d.cycles ?? 0;
            } catch (e) {}
        }
    }
}
