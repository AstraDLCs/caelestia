pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

    title: qsTr("Media")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("Configuration")

            ToggleRow {
                text: qsTr("Background")
                subtext: qsTr("Render a solid background behind the widget")
                reset: ({ node: GlobalConfig.bar.media, setting: "background" })
                checked: Config.bar.media.background
                onToggled: {
                    GlobalConfig.bar.media.background = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                text: qsTr("Auto-hide")
                subtext: qsTr("Hide the widget when no media source is available")
                reset: ({ node: GlobalConfig.bar.media, setting: "autoHide" })
                checked: Config.bar.media.autoHide
                onToggled: {
                    GlobalConfig.bar.media.autoHide = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                text: qsTr("Show title")
                subtext: qsTr("Show the track title and source in the horizontal bar")
                reset: ({ node: GlobalConfig.bar.media, setting: "showTitle" })
                checked: Config.bar.media.showTitle
                onToggled: {
                    GlobalConfig.bar.media.showTitle = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                text: qsTr("Show controls")
                subtext: qsTr("Show previous, play/pause, and next buttons in the bar")
                reset: ({ node: GlobalConfig.bar.media, setting: "showControls" })
                checked: Config.bar.media.showControls
                onToggled: {
                    GlobalConfig.bar.media.showControls = checked;
                    GlobalConfig.save();
                }
            }
        }

        SettingsSection {
            title: qsTr("Widget")

            StepperRow {
                label: qsTr("Max title length")
                subtext: qsTr("Character count before the track title is cut off")
                reset: ({ node: GlobalConfig.bar.media, setting: "maxTitleLength" })
                value: Config.bar.media.maxTitleLength
                from: 5
                to: 100
                stepSize: 1
                onMoved: v => {
                    GlobalConfig.bar.media.maxTitleLength = Math.round(v);
                    GlobalConfig.save();
                }
            }

            TextFieldRow {
                label: qsTr("Ignored players")
                subtext: qsTr("Player names to skip, comma-separated; empty follows everything")
                value: (Config.bar.media.excludedSources || []).join(", ")
                onEditingFinished: value => {
                    GlobalConfig.bar.media.excludedSources = value.split(",").map(s => s.trim()).filter(s => s.length > 0);
                    GlobalConfig.save();
                }
            }
        }
    }
}
