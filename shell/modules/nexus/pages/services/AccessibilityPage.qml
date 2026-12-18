pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var effectRows: [
        {
            id: "zoom",
            label: qsTr("Magnifier"),
            subtext: qsTr("Zoom into part of the screen with Meta+=")
        },
        {
            id: "invert",
            label: qsTr("Invert colors"),
            subtext: qsTr("Flip every color on screen")
        },
        {
            id: "colorblindnesscorrection",
            label: qsTr("Color filters"),
            subtext: qsTr("Correct for color blindness")
        }
    ]

    function systemTextStatus(): string {
        if (!Accessibility.followSystem)
            return qsTr("The shell uses its own scale");
        if (Accessibility.systemPointSize > 0)
            return qsTr("Following KDE at %1 pt (%2%)").arg(Accessibility.systemPointSize).arg(Math.round(Accessibility.systemScale * 100));

        return qsTr("Following KDE's default size");
    }

    title: qsTr("Accessibility")

    Component.onCompleted: Accessibility.refresh()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Text")
            description: qsTr("KDE sets the base text size. The shell scale adjusts it further.")

            NavRow {
                icon: "font_download"
                label: qsTr("KDE text size")
                status: root.systemTextStatus()
                onClicked: Launch.kcm("kcm_fonts")
            }

            NavRow {
                icon: "format_size"
                label: qsTr("Shell font scale")
                status: qsTr("Only affects the shell")
                onClicked: root.nState.goToSubPage(PageRegistry.indexForKey("typography"), "typography")
            }
        }

        SettingsSection {
            title: qsTr("Motion")

            ToggleRow {
                text: qsTr("Reduce motion")
                subtext: qsTr("Land every animation immediately instead of animating it")
                reset: ({ node: GlobalConfig.appearance.anim, setting: "enabled" })
                checked: !GlobalConfig.appearance.anim.enabled
                onToggled: {
                    GlobalConfig.appearance.anim.enabled = !checked;
                    GlobalConfig.save();
                }
            }
        }

        SettingsSection {
            title: qsTr("Screen")
            description: qsTr("Shortcuts and filter settings live in System Settings.")

            Repeater {
                model: root.effectRows

                delegate: ToggleRow {
                    required property var modelData

                    text: modelData.label
                    subtext: modelData.subtext
                    checked: Accessibility.isEffectLoaded(modelData.id)
                    onToggled: Accessibility.setEffect(modelData.id, checked)
                }
            }

            NavRow {
                icon: "open_in_new"
                label: qsTr("KDE accessibility settings")
                status: qsTr("Zoom, filters, and their shortcuts")
                onClicked: Launch.kcm("kcm_access")
            }
        }

        SettingsSection {
            title: qsTr("Screen reader")

            ConnectedRect {
                Layout.fillWidth: true
                implicitHeight: readerRow.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: readerRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    StyledText {
                        Layout.fillWidth: true
                        text: Accessibility.screenReaderInstalled ? qsTr("Orca is installed") : qsTr("Orca is not installed. Install the orca package to use it")
                        color: Accessibility.screenReaderInstalled ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3error
                        font: NexusStyle.secondaryFont
                        elide: Text.ElideRight
                    }

                    TextButton {
                        text: qsTr("Start Orca")
                        type: Accessibility.screenReaderInstalled ? TextButton.Filled : TextButton.Tonal
                        enabled: Accessibility.screenReaderInstalled
                        onClicked: Accessibility.startScreenReader()
                    }
                }
            }
        }
    }
}
