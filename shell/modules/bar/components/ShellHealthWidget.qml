pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus

BarIcon {
    id: root

    readonly property var report: ShellHealth.doctor
    readonly property var summary: root.report !== null && root.report.summary ? root.report.summary : null
    readonly property int errors: root.summary ? Number(root.summary.error || 0) : 0
    readonly property int warnings: root.summary ? Number(root.summary.warning || 0) : 0
    readonly property bool checked: root.report !== null
    readonly property bool needsAttention: root.errors + root.warnings > 0
    readonly property color tint: root.errors > 0 ? Colours.palette.m3error
        : (root.warnings > 0 ? Colours.palette.m3tertiary
            : (root.checked ? Colours.palette.m3primary : Colours.palette.m3secondary))
    readonly property string stateText: {
        if (!root.checked)
            return ShellHealth.doctorRunning ? qsTr("Checking") : qsTr("Not checked yet");
        if (root.errors > 0)
            return root.errors === 1 ? qsTr("1 error") : qsTr("%1 errors").arg(root.errors);
        if (root.warnings > 0)
            return root.warnings === 1 ? qsTr("1 issue") : qsTr("%1 issues").arg(root.warnings);
        return qsTr("All good");
    }

    entryId: "shellHealth"
    draggable: true
    tooltip: qsTr("Shell health: %1").arg(root.stateText)
    accessibleName: root.tooltip
    accessibleDescription: qsTr("Left-click to open Shell health. Right-click to run the checks again.")

    glyphComponent: Component {
        MaterialIcon {
            text: "health_and_safety"
            fill: root.needsAttention ? 1 : 0
            fontScale: root.iconScale
            color: root.tint

            StyledRect {
                visible: root.needsAttention
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: -Tokens.padding.extraSmall
                anchors.topMargin: -Tokens.padding.extraSmall
                implicitWidth: Tokens.padding.extraSmall * 2
                implicitHeight: implicitWidth
                radius: Tokens.rounding.full
                color: root.errors > 0 ? Colours.palette.m3error : Colours.palette.m3tertiary
            }
        }
    }

    onActivated: WindowFactory.create(null, { initialPageIdx: "shellHealth", initialSubPage: "shellHealth" })
    onContextMenuRequested: ShellHealth.refreshDoctor()
}
