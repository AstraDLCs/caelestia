pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property list<var> layouts: []
    property int activeIndex: -1
    property bool started: false

    readonly property string activeLabel: activeIndex >= 0 && activeIndex < layouts.length ? layouts[activeIndex].label : ""
    readonly property string activeToken: activeIndex >= 0 && activeIndex < layouts.length ? layouts[activeIndex].token : ""
    readonly property string activeShortLabel: shortLabel(activeLabel, activeToken)

    function start(): void {
        if (started)
            return;

        started = true;
        layoutsProc.running = true;
    }

    function refresh(): void {
        layoutsProc.running = true;
    }

    function switchTo(index: int): void {
        switchProc.command = ["qdbus6", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts.setLayout", String(index)];
        switchProc.running = true;
    }

    function shortLabel(label: string, token: string): string {
        const code = (label || "").trim().toLowerCase();
        // Windows names a language with its three-letter code rather than the two-letter
        // XKB layout name. Keep the common XKB layout names here as well as the language
        // codes, since xkb layout names are often the country ("us", "ua", "cz").
        const windowsCodes = {
            us: "ENG", gb: "ENG", au: "ENG", ca: "ENG", ie: "ENG", nz: "ENG", in: "ENG", ng: "ENG", za: "ENG", sg: "ENG",
            ru: "RUS", ua: "UKR", by: "BEL",
            de: "DEU", at: "DEU", ch: "DEU", fr: "FRA", es: "ESP", mx: "ESP", ar: "ESP", cl: "ESP", co: "ESP", pe: "ESP", ve: "ESP", latam: "ESP",
            it: "ITA", pl: "POL", cz: "CES", cs: "CES", sk: "SLK", hu: "HUN", ro: "RON", bg: "BUL", el: "ELL", gr: "ELL", tr: "TUR", nl: "NLD",
            se: "SWE", sv: "SWE", no: "NOR", nb: "NOR", nn: "NNO", da: "DAN", dk: "DAN", fi: "FIN", is: "ISL", et: "EST", lv: "LAV", lt: "LIT",
            pt: "POR", br: "PTB", he: "HEB", il: "HEB", fa: "FAS", ir: "FAS", ja: "JPN", jp: "JPN", ko: "KOR", kr: "KOR", zh: "CHS", cn: "CHS", tw: "CHT", hk: "CHT",
            af: "AFR", sq: "SQI", am: "AMH", hy: "ARM", as: "ASM", az: "AZE", eu: "EUS", be: "FRA", bn: "BEN", bs: "BOS", my: "MYA", cat: "CAT",
            hr: "HRV", en: "ENG", eo: "EPO", ka: "KAT", gl: "GLG", gu: "GUJ", hi: "HIN", id: "IND", ga: "IRI", kn: "KAN", kk: "KAZ", km: "KHM",
            ky: "KIR", lo: "LAO", mk: "MKD", ms: "MSA", ml: "MAL", mt: "MLT", mr: "MAR", mn: "MON", ne: "NEP", pa: "PAN", sr: "SRP", sl: "SLV",
            sw: "SWA", ta: "TAM", te: "TEL", th: "THA", ur: "URD", uz: "UZB", vi: "VIE", cy: "CYM", zu: "ZUL"
        };
        const mapped = windowsCodes[code];
        if (mapped)
            return mapped;

        const source = (token || label || code).replace(/\s*\([^)]*\)/, "").replace(/[^a-z]/gi, "");
        if (source.length >= 3)
            return source.slice(0, 3).toUpperCase();

        const fallback = code.replace(/[^a-z]/g, "");
        return (fallback + source).slice(0, 3).toUpperCase();
    }

    function parseLayouts(output: string): void {
        const parsed = [];
        const re = /\[Argument: \(sss\) "([^"]*)", "([^"]*)", "([^"]*)"\]/g;
        let match;
        while ((match = re.exec(output)) !== null) {
            parsed.push({
                name: match[1],
                label: match[2] || match[1],
                token: match[3] || match[1]
            });
        }

        if (parsed.length > 0)
            layouts = parsed;
        activeProc.running = true;
    }

    function parseActiveIndex(output: string): void {
        const index = parseInt(output.trim(), 10);
        activeIndex = index >= 0 && index < layouts.length ? index : -1;
    }

    Component.onCompleted: start()

    Process {
        id: layoutsProc

        command: ["qdbus6", "--literal", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts.getLayoutsList"]
        stdout: StdioCollector {
            onStreamFinished: root.parseLayouts(text)
        }
    }

    Process {
        id: activeProc

        command: ["qdbus6", "org.kde.keyboard", "/Layouts", "org.kde.KeyboardLayouts.getLayout"]
        stdout: StdioCollector {
            onStreamFinished: root.parseActiveIndex(text)
        }
    }

    Process {
        id: switchProc

        onRunningChanged: if (!running)
            activeProc.running = true
    }

    Process {
        id: dbusMonitor

        command: ["dbus-monitor", "--session", "type='signal',interface='org.kde.KeyboardLayouts'"]
        running: root.started

        stdout: SplitParser {
            onRead: text => {
                if (text.indexOf("layoutChanged") !== -1) {
                    if (!activeProc.running)
                        activeProc.running = true
                } else if (text.indexOf("layoutListChanged") !== -1) {
                    if (!layoutsProc.running)
                        layoutsProc.running = true
                }
            }
        }
    }
}
