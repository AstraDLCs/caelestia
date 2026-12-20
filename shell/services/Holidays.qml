pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.utils

Singleton {
    id: root

    readonly property string countryOverride: ""
    readonly property bool disabled: countryOverride === "NONE"

    readonly property int refreshDays: 30
    readonly property real dayMs: 86400000

    property string country: disabled ? "" : countryOverride
    property var byDate: ({})
    property var years: ({})
    property bool loaded
    property var pending: []

    function nameFor(d: date): string {
        return byDate[Qt.formatDate(d, "yyyy-MM-dd")] ?? "";
    }

    function next(): var {
        const today = Qt.formatDate(new Date(), "yyyy-MM-dd");
        const keys = Object.keys(byDate).filter(k => k >= today).sort();
        return keys.length > 0 ? {
            date: new Date(keys[0] + "T00:00:00"),
            name: byDate[keys[0]]
        } : null;
    }

    function keepYear(year: int): bool {
        const now = new Date().getFullYear();
        return year >= now - 1 && year <= now + 1;
    }

    function isFresh(year: int): bool {
        const entry = years[year];
        return !!entry && Date.now() - entry.fetched < refreshDays * dayMs;
    }

    function clearPending(year: int): void {
        const i = pending.indexOf(year);
        if (i >= 0)
            pending.splice(i, 1);
    }

    function ensureYear(year: int): void {
        if (!loaded || !country || isFresh(year) || pending.includes(year))
            return;
        pending.push(year);

        const failed = () => {
            clearPending(year);
            const y = Object.assign({}, root.years);
            y[year] = {
                fetched: Date.now() - Math.max(0, root.refreshDays - 1) * root.dayMs,
                days: root.years[year]?.days ?? []
            };
            root.years = y;
            root.save();
        };

        Requests.get(`https://date.nager.at/api/v3/PublicHolidays/${year}/${country}`, text => {
            clearPending(year);
            let list;
            try {
                list = JSON.parse(text);
            } catch (e) {}

            if (!Array.isArray(list)) {
                failed();
                return;
            }

            const english = Qt.locale().name.startsWith("en");
            const y = Object.assign({}, root.years);
            y[year] = {
                fetched: Date.now(),
                days: list.filter(h => h.global !== false).map(h => ({
                            date: h.date,
                            name: english ? h.name : (h.localName || h.name)
                        }))
            };
            root.years = y;
            root.rebuild();
            root.save();
        }, failed);
    }

    function rebuild(): void {
        const map = {};
        for (const y in years)
            for (const h of years[y].days)
                map[h.date] = h.name;
        byDate = map;
    }

    function save(): void {
        const kept = {};
        for (const y in years)
            if (keepYear(Number(y)))
                kept[y] = years[y];
        storage.setText(JSON.stringify({
            country: country,
            years: kept
        }));
    }

    function setCountry(code: string): void {
        code = (code || "").toUpperCase();
        if (!/^[A-Z]{2}$/.test(code)) {
            code = (Qt.locale().name.split("_")[1] || "").toUpperCase();
        }
        if (!/^[A-Z]{2}$/.test(code))
            return;
        if (code !== country) {
            years = {};
            byDate = {};
        }
        country = code;
        const now = new Date().getFullYear();
        ensureYear(now);
        ensureYear(now + 1);
    }

    function start(): void {
        if (disabled)
            return;
        if (countryOverride)
            setCountry(countryOverride);
        else
            detect.running = true;
    }

    Process {
        id: detect

        command: ["sh", "-c", "tz=$(timedatectl show -p Timezone --value 2>/dev/null); [ -n \"$tz\" ] || tz=$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||'); for f in /usr/share/zoneinfo/zone.tab /usr/share/zoneinfo/zone1970.tab; do [ -f \"$f\" ] && awk -F'\\t' -v tz=\"$tz\" '$3==tz { split($1, c, \",\"); print c[1]; exit }' \"$f\" && break; done"]
        stdout: StdioCollector {
            onStreamFinished: root.setCountry(text.trim().split("\n")[0])
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/holidays.json`
        onLoaded: {
            if (root.disabled) {
                root.loaded = true;
                return;
            }
            try {
                const d = JSON.parse(text());
                root.country = root.countryOverride || d.country || "";
                const loadedYears = {};
                for (const y in d.years ?? {}) {
                    const v = d.years[y];
                    if (root.keepYear(Number(y)))
                        loadedYears[y] = Array.isArray(v) ? {
                            fetched: 0,
                            days: v
                        } : v;
                }
                root.years = loadedYears;
                root.rebuild();
            } catch (e) {}
            root.loaded = true;
            root.start();
        }
        onLoadFailed: {
            root.loaded = true;
            root.start();
        }
    }

    Timer {
        running: root.loaded && root.country !== ""
        repeat: true
        interval: 6 * 3600 * 1000
        onTriggered: {
            const now = new Date().getFullYear();
            root.ensureYear(now);
            root.ensureYear(now + 1);
            root.save();
        }
    }
}
