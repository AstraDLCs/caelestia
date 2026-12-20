pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property string recordBin: Paths.bin("caelestia-record")

    readonly property alias running: props.running
    readonly property alias paused: props.paused
    readonly property alias elapsed: props.elapsed
    // A gpu-screen-recorder this shell did not start (an instant replay buffer, or one
    // launched from elsewhere) holds the capture session, so a recording cannot start.
    property bool blocked: false
    readonly property bool probing: running || needsStart || needsStop || needsPause || _starting
    // Claimed by UI that is showing the recorder state, so the probe can poll
    // quickly while someone is watching it and slowly when nobody is.
    property int refCount: 0
    property bool needsStart
    property list<string> startArgs
    property bool needsStop
    property bool needsPause
    // A start can block on a region selection before the recorder exists, so
    // keep the probe quick until it appears or the selection is abandoned.
    property bool _starting: false

    function start(extraArgs = []): void {
        if (root.blocked) {
            root.notifyBlocked();
            return;
        }
        needsStart = true;
        startArgs = extraArgs;
        _starting = true;
        startGrace.restart();
        checkProc.running = true;
    }

    function startGif(): void {
        if (root.blocked) {
            root.notifyBlocked();
            return;
        }
        needsStart = true;
        startArgs = ["--gif"];
        _starting = true;
        startGrace.restart();
        checkProc.running = true;
    }

    function notifyBlocked(): void {
        Quickshell.execDetached(["notify-send", "-a", "Caelestia Recorder", "-u", "normal", qsTr("Recording unavailable"), qsTr("gpu-screen-recorder is already running")]);
    }

    function stop(): void {
        needsStop = true;
        checkProc.running = true;
    }

    function togglePause(): void {
        needsPause = true;
        checkProc.running = true;
    }

    function launchSpectacle(): void {
        Launch.exec(["spectacle", "-R", "r"]);
    }

    // Forces a fresh probe of gpu-screen-recorder; `running` updates on exit.
    function probeRecording(): void {
        if (!checkProc.running) checkProc.running = true;
    }

    PersistentProperties {
        id: props

        property bool running: false
        property bool paused: false
        property real elapsed: 0

        reloadableId: "recorder"
    }

    property bool _wasRunning: false

    Process {
        id: checkProc

        // Exit code 0: a recording this shell started is live; 2: a gpu-screen-recorder
        // this shell did not start is holding the capture session; 1: nothing is running.
        // Only caelestia-record's own recording carries its IPC socket argument.
        command: ["bash", "-c", `
pids=$(pidof gpu-screen-recorder 2>/dev/null) || exit 1
own=0
foreign=0
for pid in $pids; do
    mapfile -d '' -t argv < "/proc/$pid/cmdline" 2>/dev/null || continue
    if [[ "\${argv[*]}" == *caelestia-gsr.sock* ]]; then
        own=1
    else
        foreign=1
    fi
done
[ "$own" = 1 ] && exit 0
[ "$foreign" = 1 ] && exit 2
exit 1
`]
        onExited: code => { // qmllint disable signal-handler-parameters
            let isRunning = (code === 0);
            root.blocked = (code === 2);

            if (isRunning && !root._wasRunning) {
                props.elapsed = 0;
                props.paused = false;
            }

            if (root._starting && isRunning) {
                root._starting = false;
                startGrace.stop();
            }

            root._wasRunning = isRunning;
            props.running = isRunning;

            if (isRunning) {
                if (root.needsStop) {
                    Launch.exec([root.recordBin, "--stop"]);
                    props.running = false;
                    props.paused = false;
                    root._starting = false;
                    startGrace.stop();
                    probeSoon.restart();
                } else if (root.needsPause) {
                    Launch.exec([root.recordBin, "--pause"]);
                    props.paused = !props.paused;
                }
            } else if (root.needsStart && !root.blocked) {
                Launch.exec([root.recordBin, ...root.startArgs]);
            }

            root.needsStart = false;
            root.needsStop = false;
            root.needsPause = false;
        }
    }

    Timer {
        interval: root.probing || root.refCount > 0 ? 500 : 10000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: {
            if (!checkProc.running) {
                checkProc.running = true;
            }
        }
    }

    Timer {
        id: probeSoon

        interval: 1500
        onTriggered: {
            if (!checkProc.running) {
                checkProc.running = true;
            }
        }
    }

    // Gives up on a start that never produced a recorder, e.g. a cancelled
    // region selection, so the fast poll does not run until the next start.
    Timer {
        id: startGrace

        interval: 60000
        onTriggered: root._starting = false
    }

    Timer {
        interval: 1000
        repeat: true
        running: props.running && !props.paused

        onTriggered: {
            props.elapsed++;
        }
    }
}
