pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config

Singleton {
    readonly property real panelRounding: Config.appearance.rounding.extraLarge
}
