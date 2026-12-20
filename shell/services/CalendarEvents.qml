pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils

Singleton {
    id: root

    readonly property var sources: GlobalConfig.services.calendarSources.values ?? []
    readonly property int days: Math.max(1, GlobalConfig.services.calendarDays)

    property var events: []
    property var errors: []
    property bool loading: false
    property double updatedAt: 0

    /// A re-read asked for while one was already running: "" for nothing, otherwise the
    /// kind of request to run once the current read finishes. A forced request wins over
    /// a soft one, since it subsumes it.
    property string _queued: ""

    readonly property bool configured: root.sources.length > 0

    function commandFor(force: bool): var {
        const args = ["python3", Quickshell.shellPath("scripts/calendar_events.py"), "--days", String(root.days)];
        if (force)
            args.push("--refresh");
        for (const source of root.sources) {
            const name = (source.name || "").trim() || "Calendar";
            const url = (source.url || "").trim();
            if (url)
                args.push("--source", `${name}=${url}`);
        }
        return args;
    }

    function eventsOn(date: date): var {
        const start = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
        const end = start + 86400000;
        return root.events.filter(event => event.start.getTime() < end && event.end.getTime() > start);
    }

    function hasEventsOn(date: date): bool {
        return root.eventsOn(date).length > 0;
    }

    function apply(output: string): void {
        root.loading = false;
        try {
            const parsed = JSON.parse(output);
            root.errors = parsed.errors ?? [];
            root.events = (parsed.events ?? []).map(item => ({
                uid: item.uid,
                summary: item.summary,
                location: item.location,
                source: item.source,
                allDay: item.allDay,
                day: item.day,
                start: new Date(item.startMs),
                end: new Date(item.endMs)
            }));
            root.updatedAt = Date.now();
        } catch (error) {
            root.errors = [{ source: "Calendar", error: String(error) }];
        }
    }

    function refresh(force = false): void {
        if (!root.configured)
            return;

        const kind = force ? "force" : "soft";
        if (calendarProcess.running) {
            if (kind === "force" || root._queued === "")
                root._queued = kind;
            return;
        }

        root.loading = true;
        calendarProcess.command = root.commandFor(force);
        calendarProcess.running = true;
    }

    onSourcesChanged: root.refresh()
    onDaysChanged: root.refresh()
    Component.onCompleted: root.refresh()

    Process {
        id: calendarProcess

        stdout: StdioCollector {
            onStreamFinished: root.apply(text)
        }

        onExited: code => {
            root.loading = false;
            if (code !== 0 && root.errors.length === 0)
                root.errors = [{ source: "Calendar", error: `calendar_events.py exited with ${code}` }];

            if (root._queued !== "") {
                const force = root._queued === "force";
                root._queued = "";
                root.refresh(force);
            }
        }
    }

    Timer {
        interval: 5 * 60 * 1000
        running: root.configured
        repeat: true
        onTriggered: root.refresh()
    }
}
