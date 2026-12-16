pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.components

Item {
    id: root

    property string preview: ""
    property real previewSize: iconLabel.implicitHeight
    property alias icon: iconLabel.text
    property alias color: iconLabel.color
    property alias animate: iconLabel.animate
    property alias fill: iconLabel.fill
    readonly property alias iconLabel: iconLabel

    Layout.alignment: Qt.AlignVCenter
    Layout.preferredWidth: implicitWidth
    implicitWidth: root.preview.length > 0 ? root.previewSize : iconLabel.implicitWidth
    implicitHeight: root.preview.length > 0 ? root.previewSize : iconLabel.implicitHeight

    Loader {
        id: previewLoader

        anchors.fill: parent
        active: root.visible && root.preview.length > 0
        visible: active

        sourceComponent: Image {
            source: root.preview
            asynchronous: true
            sourceSize.width: root.previewSize
            sourceSize.height: root.previewSize
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }
    }

    MaterialIcon {
        id: iconLabel

        anchors.centerIn: parent
        visible: root.preview.length === 0
    }
}
