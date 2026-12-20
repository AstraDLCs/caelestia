pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.controls

Singleton {
    id: root

    readonly property list<MenuItem> launchingStyleItems: [
        MenuItem {
            property string value: "circle"

            text: qsTr("Circular Spinner")
        },
        MenuItem {
            property string value: "bounce"

            text: qsTr("Elastic Bounce")
        },
        MenuItem {
            property string value: "pulse"

            text: qsTr("Breathing glow / aura")
        },
        MenuItem {
            property string value: "orbit"

            text: qsTr("Orbiting Satellite")
        },
        MenuItem {
            property string value: "dots"

            text: qsTr("Pulsing wave dots")
        }
    ]

    readonly property list<MenuItem> windowGroupingItems: [
        MenuItem {
            property int value: DockWindowGrouping.Combined

            text: qsTr("Group all windows")
        },
        MenuItem {
            property int value: DockWindowGrouping.PinnedFirst

            text: qsTr("Pinned icon holds first window")
        },
        MenuItem {
            property int value: DockWindowGrouping.Ungrouped

            text: qsTr("No grouping")
        }
    ]

    readonly property list<MenuItem> labelModeItems: [
        MenuItem {
            property string value: "none"

            text: qsTr("None")
        },
        MenuItem {
            property string value: "name"

            text: qsTr("Application name")
        },
        MenuItem {
            property string value: "title"

            text: qsTr("Window title")
        }
    ]

    readonly property list<MenuItem> indicatorStyleItems: [
        MenuItem {
            property string value: "pill"

            text: qsTr("Pill / Dash")
        },
        MenuItem {
            property string value: "dot"

            text: qsTr("Dot")
        },
        MenuItem {
            property string value: "bar"

            text: qsTr("Line / Bar")
        },
        MenuItem {
            property string value: "none"

            text: qsTr("None")
        }
    ]
}
