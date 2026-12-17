pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils

// The one notice the shell shows for itself after a recovery: the launcher had to leave
// plugins out, or put an update back. It appears once per record and says what happened,
// what was changed, and what was not touched.
FloatingWindow {
    id: root

    // The gate holds the notice back until the record and the plugin list are both loaded,
    // so the copy is final by the time this window exists: the height it measures while
    // hidden is the height it keeps, which matters because a floating window cannot be
    // resized once it is shown.
    readonly property int contentWidth: 520
    readonly property string kind: ShellHealth.recovery === null ? "" : ShellHealth.recovery.kind
    readonly property bool pluginRecovery: root.kind === "safe-mode" || root.kind === "native-crash"
    readonly property var suspect: ShellHealth.suspect
    readonly property string heading: ShellHealth.recoveryTitle
    readonly property string body: ShellHealth.recoveryDetail
    readonly property string suspectLine: root.suspect === null ? "" : qsTr("The last plugin you turned on was %1, so it is the first one to look at.").arg(root.suspect.name)

    signal dismissed

    function dismiss(): void {
        root.visible = false;
        root.dismissed();
    }

    function openPlugins(): void {
        Launch.exec([Paths.bin("caelestia"), "shell", "nexus", "openPage", "plugins", "plugins"]);
        root.dismiss();
    }

    function openUpdates(): void {
        Launch.exec([Paths.bin("caelestia"), "shell", "nexus", "openPage", "updates", "updates"]);
        root.dismiss();
    }

    function report(): void {
        ShellHealth.copyReport();
        ShellHealth.openIssue();
        root.dismiss();
    }

    function turnPluginsBackOn(): void {
        ShellHealth.turnPluginsBackOn();
        root.dismiss();
    }

    function disableSuspect(): void {
        if (root.suspect !== null)
            PluginLoader.setPluginEnabled(root.suspect.id || root.suspect.name, false);
        root.dismiss();
    }

    Config.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    Tokens.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    contentItem.Config.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    contentItem.Tokens.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")

    implicitWidth: root.contentWidth + Tokens.padding.largeIncreased * 2
    implicitHeight: layout.implicitHeight + Tokens.padding.largeIncreased * 2
    minimumSize.width: root.implicitWidth
    minimumSize.height: root.implicitHeight
    color: Colours.tPalette.m3surface
    surfaceFormat.opaque: false
    title: root.heading
    visible: true

    // Closing from the title bar hides the window without going through `dismiss`.
    onClosed: root.dismissed()

    ColumnLayout {
        id: layout

        x: Tokens.padding.largeIncreased
        y: Tokens.padding.largeIncreased
        width: root.contentWidth
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignTop
                text: root.kind === "rolled-back" ? "undo" : "health_and_safety"
                fontStyle: Tokens.font.icon.large
                color: Colours.palette.m3primary
            }

            StyledText {
                Layout.fillWidth: true
                text: root.heading
                font: Tokens.font.title.medium
                color: Colours.palette.m3onSurface
                wrapMode: Text.Wrap
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.large
            text: root.body
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.Wrap
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.large
            visible: root.suspectLine !== ""
            text: root.suspectLine
            font: Tokens.font.label.medium
            color: Colours.palette.m3onSurface
            wrapMode: Text.Wrap
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            TextButton {
                visible: root.suspect !== null
                text: root.suspect === null ? "" : qsTr("Disable %1").arg(root.suspect.name)
                type: TextButton.Tonal
                onClicked: root.disableSuspect()
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                visible: root.pluginRecovery
                text: qsTr("Review plugins")
                type: TextButton.Filled
                onClicked: root.openPlugins()
            }

            TextButton {
                visible: root.kind === "rolled-back"
                text: qsTr("Open Updates")
                type: TextButton.Filled
                onClicked: root.openUpdates()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            TextButton {
                text: qsTr("Report the crash")
                onClicked: root.report()
            }

            TextButton {
                visible: PluginLoader.safeMode
                text: qsTr("Turn plugins back on")
                onClicked: root.turnPluginsBackOn()
            }

            Item {
                Layout.fillWidth: true
            }

            TextButton {
                text: qsTr("Not now")
                onClicked: root.dismiss()
            }
        }
    }
}
