pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var predefinedIds: ["logout", "reboot", "shutdown", "sleep", "hibernate", "lock", "changeUser"]
    readonly property var defaultLabels: ({
        logout: qsTr("Log out"),
        reboot: qsTr("Restart"),
        shutdown: qsTr("Shut down"),
        sleep: qsTr("Sleep"),
        hibernate: qsTr("Hibernate"),
        lock: qsTr("Lock"),
        changeUser: qsTr("Switch user")
    })
    readonly property var predefinedItems: {
        const present = (Config.session.entries.values ?? []).filter(e => e?.id).map(e => e.id);
        return root.predefinedIds.filter(id => !present.includes(id)).map(id => ({
            id: id,
            label: root.defaultLabels[id],
            icon: Config.session.icons[id] || "help_outline",
            commandText: (Config.session.commands[id] ?? []).join(" ")
        }));
    }
    readonly property bool hasMediaEntry: (Config.session.entries.values ?? []).some(e => e?.type === "media")

    function commandList(text: string): var {
        return text.trim().split(/\s+/).filter(s => s.length > 0);
    }

    title: qsTr("Session")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SettingsSection {
            title: qsTr("General")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Enabled")
                subtext: qsTr("Show the session (power) menu")
                reset: ({ node: GlobalConfig.session, setting: "enabled" })
                checked: Config.session.enabled
                onToggled: GlobalConfig.session.enabled = checked
            }

            ToggleRow {
                Layout.fillWidth: true
                enabled: Config.session.enabled
                text: qsTr("Vim keybinds")
                subtext: qsTr("Navigate the session menu with hjkl")
                reset: ({ node: GlobalConfig.session, setting: "vimKeybinds" })
                checked: Config.session.vimKeybinds
                onToggled: GlobalConfig.session.vimKeybinds = checked
            }

            StepperRow {
                visible: root.hasMediaEntry
                enabled: Config.session.enabled
                opacity: enabled ? 1 : 0.5
                label: qsTr("Animation speed")
                subtext: qsTr("Playback speed multiplier for the session animation")
                reset: ({ node: GlobalConfig.general, setting: "sessionGifSpeed" })
                value: Config.general.sessionGifSpeed
                from: 0.2
                to: 2.5
                stepSize: 0.1
                onMoved: v => GlobalConfig.general.sessionGifSpeed = v
            }
        }

        SettingsSection {
            title: qsTr("Menu entries")
            enabled: Config.session.enabled
            disabledReason: qsTr("Turn on Enabled above to change these.")
            description: qsTr("Drag entries to rearrange the session menu. Predefined actions keep their shared Launcher commands; custom entries and media are fully configurable.")

            action: SectionAction {
                text: qsTr("Reset defaults")
                onClicked: resetDialog.open()
            }

            SessionEntryList {
                id: entryList

                entries: Config.session.entries.values
                predefinedIds: root.predefinedIds
                defaultLabels: root.defaultLabels
                mediaSpeed: Config.general.sessionGifSpeed

                onEntryMoved: (from, to) => {
                    GlobalConfig.session.entries.move(from, to);
                    GlobalConfig.save();
                }

                onEntryRemoved: index => {
                    GlobalConfig.session.entries.remove(index);
                    GlobalConfig.save();
                }

                onEntryLabelChanged: (index, label) => {
                    const entry = GlobalConfig.session.entries.at(index);
                    if (entry) {
                        // Keep a predefined entry translated while its label is the default one.
                        entry.label = label === root.defaultLabels[entry.id] ? "" : label;
                        GlobalConfig.save();
                    }
                }

                onEntryIconChanged: (index, icon) => {
                    const entry = GlobalConfig.session.entries.at(index);
                    if (entry) {
                        entry.icon = icon;
                        GlobalConfig.save();
                    }
                }

                onEntryCommandChanged: (index, command) => {
                    const entry = GlobalConfig.session.entries.at(index);
                    if (entry && (!entry.id || !root.predefinedIds.includes(entry.id))) {
                        entry.command = command;
                        GlobalConfig.save();
                    }
                }

                onEntryMediaChanged: (index, media) => {
                    const entry = GlobalConfig.session.entries.at(index);
                    if (entry) {
                        entry.media = media;
                        GlobalConfig.save();
                    }
                }
            }

            AddSessionEntryButton {
                rootParent: root.flickable
                predefinedItems: root.predefinedItems

                onAddPredefined: id => {
                    GlobalConfig.session.entries.insert({
                        type: "button",
                        id: id,
                        label: ""
                    });
                    GlobalConfig.save();
                }

                onAddCustom: (label, icon, command) => {
                    GlobalConfig.session.entries.insert({
                        type: "button",
                        id: "",
                        label: label,
                        icon: icon,
                        command: root.commandList(command)
                    });
                    GlobalConfig.save();
                }

                onAddMedia: (label, mediaPath) => {
                    GlobalConfig.session.entries.insert({
                        type: "media",
                        id: mediaPath === "" ? "gif" : "",
                        label: label,
                        media: mediaPath
                    });
                    GlobalConfig.save();
                }
            }

            NexusDialog {
                id: resetDialog

                title: qsTr("Reset session entries?")
                message: qsTr("This will restore the default 5 session menu entries and their original order.")
                confirmText: qsTr("Reset")
                destructive: true
                onConfirmed: {
                    entryList.collapse();
                    const session = GlobalConfig.session;
                    session.resetOption("entries");
                    session.resetOption("icons");
                    GlobalConfig.save();
                }
            }
        }
    }
}
