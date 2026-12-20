pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Services

Singleton {
    id: root

    readonly property var results: KRunnerBridge.results

    function search(text: string): void {
        KRunnerBridge.search(text);
    }

    function clear(): void {
        KRunnerBridge.clear();
    }

    function run(id: string, actionId: string): void {
        KRunnerBridge.run(id, actionId ?? "");
    }

    /// The runner manager lives in the shell process, so a config it reads on startup
    /// only takes effect here after it is told to re-read it.
    function reloadConfiguration(): void {
        KRunnerBridge.reloadConfiguration();
    }
}
