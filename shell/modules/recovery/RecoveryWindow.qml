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

    // A floating window keeps the size it is shown at: Quickshell only applies the implicit
    // size while the window is hidden, and both the wrapped text and the plugins the suspect
    // is picked from arrive after it is shown. So the height is the one the longest copy of
    // each kind needs rather than a measurement of the current one: a heading, two
    // paragraphs, and one or two rows of buttons against `contentWidth`.
    readonly property int contentWidth: 520
    readonly property int contentHeight: root.pluginRecovery ? 300 : 220
    readonly property var recovery: ShellHealth.recovery
    readonly property string kind: root.recovery === null ? "" : root.recovery.kind
    readonly property bool pluginRecovery: root.kind === "safe-mode" || root.kind === "native-crash"
    readonly property var suspect: ShellHealth.suspect

    readonly property string heading: {
        switch (root.kind) {
        case "rolled-back":
            return qsTr("Caelestia rolled back the update");
        case "native-crash":
            return qsTr("Caelestia restarted without plugins after crashing twice");
        default:
            return qsTr("Caelestia needed safe mode");
        }
    }

    readonly property string body: {
        switch (root.kind) {
        case "rolled-back":
            return root.recovery !== null && root.recovery.detail !== ""
                ? qsTr("The new build did not start, so the previous one (%1) was put back. Nothing you had was deleted.").arg(root.recovery.detail)
                : qsTr("The new build did not start, so the previous one was put back. Nothing you had was deleted.");
        case "native-crash":
            return qsTr("The shell crashed twice in a row, so it was started with plugins turned off. Nothing was deleted and your settings are unchanged.");
        default:
            return qsTr("The shell failed to start 3 times in a row, so it was started with plugins turned off. Nothing was deleted and your settings are unchanged.");
        }
    }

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

    implicitWidth: root.contentWidth + Tokens.padding.largeIncreased * 2
    implicitHeight: root.contentHeight + Tokens.padding.largeIncreased * 2
    minimumSize.width: 420
    color: Colours.tPalette.m3surface
    surfaceFormat.opaque: false
    title: root.heading
    visible: true

    onClosed: root.dismissed()

    ColumnLayout {
        id: layout

        x: Tokens.padding.largeIncreased
        y: Tokens.padding.largeIncreased
        width: root.contentWidth
        height: root.contentHeight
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

        // The height is the one the longest copy needs, so when this one is shorter the
        // slack goes here instead of stretching the buttons.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            TextButton {
                visible: root.pluginRecovery && root.suspect !== null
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
                visible: root.pluginRecovery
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
