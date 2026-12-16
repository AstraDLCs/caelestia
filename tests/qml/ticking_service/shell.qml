import QtQuick
import Quickshell
import Caelestia.Services

ShellRoot {
    PersistentProperties {
        id: state

        property int reloads: 0
        reloadableId: "tickingService"
    }

    ServiceRef { service: Cpu }
    ServiceRef { service: Memory }

    // A new engine can finish loading before the previous one is destroyed.
    // Require a sample and another turn of the event loop after each reload.
    Timer {
        interval: 100
        running: Memory.total > 1
        onTriggered: {
            if (state.reloads === 2) {
                console.log("Resource polling survived two reloads");
                Qt.quit();
                return;
            }
            state.reloads++;
            Quickshell.reload(false);
        }
    }
}
