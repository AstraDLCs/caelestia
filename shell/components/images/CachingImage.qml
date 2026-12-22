import QtQuick
import Quickshell
import Caelestia.Images

Image {
    id: root

    property string path
    property int revision: 0
    property bool _ready: false
    property bool _reloading: false

    Component.onCompleted: root._ready = true

    onRevisionChanged: {
        if (!root._ready || root.path === "")
            return;
        root._reloading = true;
        Qt.callLater(() => {
            if (root)
                root._reloading = false;
        });
    }

    asynchronous: true
    fillMode: Image.PreserveAspectCrop
    source: root._reloading ? "" : IUtils.urlForPath(path, fillMode)
    sourceSize: {
        const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
        return Qt.size(width * dpr, height * dpr);
    }
}
