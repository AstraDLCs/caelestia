pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property int maxCities: 5

    property var zones: []
    property var cities: []
    property var offsets: ({})
    // Set when a city is added while the offset process is still running; the process
    // reads the city list when it starts, so a rerun is needed to pick the new one up.
    property bool offsetsDirty: false
    property bool adding

    readonly property int homeOffset: -new Date().getTimezoneOffset() + 0 * Time.hours

    readonly property var list: {
        void Time.minutes;
        const out = [];
        for (const z of cities) {
            const info = zones.find(x => x.zone === z) ?? {
                zone: z,
                city: cityName(z),
                region: z.split("/")[0],
                cc: "",
                lat: NaN,
                lon: NaN
            };
            const off = offsets[z];
            if (off === undefined)
                continue;
            out.push(Object.assign({}, info, describe(info, off)));
        }
        return out.sort((a, b) => a.offset - b.offset);
    }

    function cityName(zone: string): string {
        return zone.split("/").pop().replace(/_/g, " ");
    }

    function shortName(city: string): string {
        const words = city.split(/[\s-]+/).filter(w => w.length > 0);
        return (words.length > 1 ? words.map(w => w[0]).join("").slice(0, 3) : city.slice(0, 3)).toUpperCase();
    }

    function describe(info: var, off: int): var {
        const now = Date.now();
        const local = new Date(now + off * 60000);
        const mins = local.getUTCHours() * 60 + local.getUTCMinutes();
        const home = new Date();
        const homeDay = Date.UTC(home.getFullYear(), home.getMonth(), home.getDate());
        const cityDay = Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate());
        const dayDiff = Math.round((cityDay - homeDay) / 86400000);
        const sun = sunTimes(info.lat, info.lon, local, off);

        let phase = "day";
        if (sun.polar === "night")
            phase = "night";
        else if (!sun.polar) {
            const near = m => Math.abs(mins - m) <= 40 || Math.abs(mins - m) >= 1440 - 40;
            if (near(sun.rise) || near(sun.set))
                phase = "twilight";
            else if (mins < sun.rise || mins >= sun.set)
                phase = "night";
        }

        return {
            offset: off,
            diff: off - homeOffset,
            minutes: mins,
            hours: local.getUTCHours(),
            mins: local.getUTCMinutes(),
            dayDiff: dayDiff,
            weekday: local.getUTCDay(),
            short: shortName(info.city),
            phase: phase,
            sun: sun
        };
    }

    function sunTimes(lat: real, lon: real, local: date, off: int): var {
        if (isNaN(lat) || isNaN(lon))
            return {
                polar: "unknown"
            };
        const rad = Math.PI / 180;
        const start = Date.UTC(local.getUTCFullYear(), 0, 0);
        const n = Math.floor((Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate()) - start) / 86400000);
        const lngHour = lon / 15;

        const calc = rising => {
            const t = n + ((rising ? 6 : 18) - lngHour) / 24;
            const m = 0.9856 * t - 3.289;
            let l = m + 1.916 * Math.sin(m * rad) + 0.020 * Math.sin(2 * m * rad) + 282.634;
            l = ((l % 360) + 360) % 360;
            let ra = Math.atan(0.91764 * Math.tan(l * rad)) / rad;
            ra = ((ra % 360) + 360) % 360;
            ra = (ra + Math.floor(l / 90) * 90 - Math.floor(ra / 90) * 90) / 15;
            const sinDec = 0.39782 * Math.sin(l * rad);
            const cosDec = Math.cos(Math.asin(sinDec));
            const cosH = (Math.cos(90.833 * rad) - sinDec * Math.sin(lat * rad)) / (cosDec * Math.cos(lat * rad));
            if (cosH > 1)
                return "night";
            if (cosH < -1)
                return "day";
            const h = (rising ? 360 - Math.acos(cosH) / rad : Math.acos(cosH) / rad) / 15;
            const ut = (((h + ra - 0.06571 * t - 6.622 - lngHour) % 24) + 24) % 24;
            return Math.round(((ut * 60 + off) % 1440 + 1440) % 1440);
        };

        const rise = calc(true);
        const set = calc(false);
        if (typeof rise === "string")
            return {
                polar: rise
            };
        if (typeof set === "string")
            return {
                polar: set
            };
        return {
            rise: rise,
            set: set
        };
    }

    function search(text: string): var {
        const q = text.trim().toLowerCase();
        if (!q)
            return [];
        const scored = [];
        for (const z of zones) {
            if (cities.includes(z.zone))
                continue;
            const city = z.city.toLowerCase();
            let score = -1;
            if (city.startsWith(q))
                score = 0;
            else if (city.split(" ").some(w => w.startsWith(q)))
                score = 1;
            else if (z.cc.toLowerCase() === q)
                score = 2;
            else if (z.zone.toLowerCase().includes(q))
                score = 3;
            if (score >= 0)
                scored.push([score, z]);
        }
        return scored.sort((a, b) => a[0] - b[0] || a[1].city.localeCompare(b[1].city)).slice(0, 5).map(x => x[1]);
    }

    function add(zone: string): void {
        if (cities.includes(zone) || cities.length >= maxCities)
            return;
        cities = [...cities, zone];
        save();
        refreshOffsets();
    }

    function remove(zone: string): void {
        cities = cities.filter(z => z !== zone);
        save();
    }

    function refreshOffsets(): void {
        if (cities.length === 0)
            return;
        if (offsetProc.running) {
            offsetsDirty = true;
            return;
        }
        offsetsDirty = false;
        offsetProc.command = ["sh", "-c", "for z in \"$@\"; do printf '%s %s\\n' \"$z\" \"$(TZ=\"$z\" date +%z)\"; done", "sh", ...cities];
        offsetProc.running = true;
    }

    function save(): void {
        storage.setText(JSON.stringify(cities));
    }

    Process {
        id: zoneProc

        running: true
        command: ["sh", "-c", "cat /usr/share/zoneinfo/zone.tab 2>/dev/null || cat /usr/share/zoneinfo/zone1970.tab"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                const re = /^([+-])(\d{2})(\d{2})(\d{2})?([+-])(\d{3})(\d{2})(\d{2})?$/;
                for (const line of text.split("\n")) {
                    if (!line || line.startsWith("#"))
                        continue;
                    const [cc, coord, zone] = line.split("\t");
                    const m = re.exec(coord ?? "");
                    if (!zone || !m)
                        continue;
                    const lat = (m[1] === "-" ? -1 : 1) * (+m[2] + +m[3] / 60 + (+m[4] || 0) / 3600);
                    const lon = (m[5] === "-" ? -1 : 1) * (+m[6] + +m[7] / 60 + (+m[8] || 0) / 3600);
                    out.push({
                        zone: zone,
                        city: root.cityName(zone),
                        region: zone.split("/")[0].replace(/_/g, " "),
                        cc: cc.split(",")[0],
                        lat: lat,
                        lon: lon
                    });
                }
                root.zones = out;
            }
        }
    }

    Process {
        id: offsetProc

        onRunningChanged: {
            if (!running && root.offsetsDirty)
                root.refreshOffsets();
        }

        stdout: StdioCollector {
            onStreamFinished: {
                const o = Object.assign({}, root.offsets);
                for (const line of text.trim().split("\n")) {
                    const [zone, z] = line.split(" ");
                    const m = /^([+-])(\d{2})(\d{2})$/.exec(z ?? "");
                    if (zone && m)
                        o[zone] = (m[1] === "-" ? -1 : 1) * (+m[2] * 60 + +m[3]);
                }
                root.offsets = o;
            }
        }
    }

    Timer {
        running: root.cities.length > 0
        repeat: true
        interval: 15 * 60 * 1000
        onTriggered: root.refreshOffsets()
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/world-clocks.json`
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.cities = Array.isArray(d) ? d.filter(z => typeof z === "string") : [];
            } catch (e) {}
            root.refreshOffsets();
        }
    }
}
