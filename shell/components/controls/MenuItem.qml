pragma ComponentBehavior: Bound

import QtQuick

QtObject {
    property string text: ""
    property string icon
    // Optional preview image (a URL, usually a data URL) shown instead of the icon.
    property string preview: ""
    property string trailingIcon
    property string activeIcon: icon
    property string activeText: text
    property bool visible: true
    property var submenu: []
    property var value
    property bool enabled: true

    signal clicked
}
