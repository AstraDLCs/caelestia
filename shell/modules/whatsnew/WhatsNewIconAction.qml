pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls

IconButton {
    id: root

    property string description: ""

    Layout.alignment: Qt.AlignVCenter
    type: IconButton.Tonal
    padding: Tokens.padding.medium
    accessibleName: root.description

    Loader {
        asynchronous: true
        active: root.description !== ""
        width: 0
        height: 0

        sourceComponent: Component {
            Tooltip {
                target: root
                text: root.description
            }
        }
    }
}
