import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> lyricsItems: [
        MenuItem {
            text: qsTr("Auto")
        },
        MenuItem {
            text: qsTr("Local")
        },
        MenuItem {
            text: "LRCLIB"
        },
        MenuItem {
            text: "NetEase"
        }
    ]

    readonly property list<MenuItem> gpuItems: [
        MenuItem {
            text: qsTr("Auto")
        },
        MenuItem {
            text: "NVIDIA"
        },
        MenuItem {
            text: qsTr("Generic")
        },
        MenuItem {
            text: qsTr("None")
        }
    ]

    readonly property list<string> gpuValues: ["", "NVIDIA", "GENERIC", "None"]

    // Visualiser capture source (there must be one for each value of the VisualiserInput enum)
    readonly property list<MenuItem> visualiserInputItems: [
        MenuItem {
            text: qsTr("Output")
            value: VisualiserInput.Output
        },
        MenuItem {
            text: qsTr("Input")
            value: VisualiserInput.Input
        }
    ]

    function alarmSoundName(name: string): string {
        if (!name)
            return qsTr("Shell chime");

        const parts = String(name).split("/");
        const file = parts[parts.length - 1].replace(/\.[^/.]+$/, "").replace(/-/g, " ");
        return parts.length > 1 ? qsTr("%1 · %2").arg(file).arg(parts[0]) : file;
    }

    function gpuKeyToIndex(key: string): int {
        const u = (key ?? "").trim().toUpperCase();
        if (u === "")
            return 0;
        if (u === "NVIDIA")
            return 1;
        if (u === "GENERIC")
            return 2;
        return 3;
    }

    title: qsTr("System Services")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Variants {
            id: playerVariants

            model: [...new Set(Players.list.map(p => Players.getIdentity(p)).filter(id => id))]

            MenuItem {
                required property string modelData

                text: modelData
                icon: modelData === GlobalConfig.services.defaultPlayer ? "check" : ""
                activeIcon: "music_note"
            }
        }

        SettingsSection {
            title: qsTr("Media & lyrics")

            SelectRow {
                label: qsTr("Lyrics backend")
                subtext: qsTr("Source used to fetch synced lyrics")
                menuItems: root.lyricsItems
                active: root.lyricsItems[Lyrics.preferredBackend] ?? root.lyricsItems[0]
                onSelected: item => Lyrics.preferredBackend = root.lyricsItems.indexOf(item)
            }

            ToggleRow {
                text: qsTr("Romanize lyrics")
                subtext: qsTr("Use Latin letters for Hindi lyrics (approximate; requires ICU)")
                reset: ({ node: GlobalConfig.services, setting: "romanizeIndicLyrics" })
                checked: GlobalConfig.services.romanizeIndicLyrics
                enabled: Lyrics.romanizationAvailable
                onToggled: GlobalConfig.services.romanizeIndicLyrics = checked
            }

            FontPickerRow {
                id: lyricsFontPicker

                rootParent: root.flickable
                icon: "font_download"
                label: GlobalConfig.services.lyricsArabicFont ? qsTr("Urdu lyrics font: %1").arg(GlobalConfig.services.lyricsArabicFont) : qsTr("Urdu lyrics font: Automatic")
                header: qsTr("Choose an installed font")
                selectedFamily: GlobalConfig.services.lyricsArabicFont
                allowAutomatic: true
                onOpenChanged: if (open) selectedFamily = GlobalConfig.services.lyricsArabicFont
                onFontSelected: family => GlobalConfig.services.lyricsArabicFont = family
            }

            SelectRow {
                label: qsTr("Default player")
                subtext: qsTr("Preferred media player when several are open")
                menuItems: playerVariants.instances
                active: menuItems.find(i => i.text === GlobalConfig.services.defaultPlayer) ?? null
                fallbackIcon: "music_note"
                fallbackText: GlobalConfig.services.defaultPlayer || qsTr("Auto")
                onSelected: item => GlobalConfig.services.defaultPlayer = item.text
            }
        }

        SettingsSection {
            title: qsTr("Input increments")

            StepperRow {
                label: qsTr("Volume step")
                subtext: qsTr("Amount the volume changes per scroll (%)")
                reset: ({ node: GlobalConfig.services, setting: "audioIncrement" })
                value: Math.round(GlobalConfig.services.audioIncrement * 100)
                from: 1
                to: 50
                stepSize: 1
                onMoved: v => GlobalConfig.services.audioIncrement = v / 100
            }

            StepperRow {
                label: qsTr("Brightness step")
                subtext: qsTr("Amount the brightness changes per scroll (%)")
                reset: ({ node: GlobalConfig.services, setting: "brightnessIncrement" })
                value: Math.round(GlobalConfig.services.brightnessIncrement * 100)
                from: 1
                to: 50
                stepSize: 1
                onMoved: v => GlobalConfig.services.brightnessIncrement = v / 100
            }

            StepperRow {
                label: qsTr("Max volume")
                subtext: qsTr("Upper limit for output volume (%)")
                reset: ({ node: GlobalConfig.services, setting: "maxVolume" })
                value: Math.round(GlobalConfig.services.maxVolume * 100)
                from: 50
                to: 200
                stepSize: 5
                onMoved: v => GlobalConfig.services.maxVolume = v / 100
            }
        }

        SettingsSection {
            title: qsTr("Timers")

            Variants {
                id: alarmSoundVariants

                model: Audio.systemSounds

                MenuItem {
                    required property string modelData

                    text: root.alarmSoundName(modelData)
                    value: modelData
                }
            }

            SelectRow {
                label: qsTr("Alarm sound")
                subtext: qsTr("Played when a timer or focus phase ends")
                menuItems: alarmSoundVariants.instances
                active: menuItems.find(i => i.value === GlobalConfig.services.timerAlarmSound) ?? null
                fallbackText: root.alarmSoundName(GlobalConfig.services.timerAlarmSound)
                onSelected: item => {
                    GlobalConfig.services.timerAlarmSound = item.value;
                    if (!Audio.playSystemSound(item.value, GlobalConfig.audio.sounds.notificationVolume))
                        Audio.playNotification();
                }
            }
        }

        SettingsSection {
            title: qsTr("Service tuning")

            NavRow {
                icon: "chat"
                label: qsTr("Discord Rich Presence")
                status: qsTr("Broadcast your status to Vesktop")
                onClicked: root.nState.openSubPage("arpc")
            }

            StepperRow {
                label: qsTr("Visualizer bars")
                subtext: qsTr("Number of bars in the audio visualizers")
                enabled: Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.services, setting: "visualiserBars" })
                value: GlobalConfig.services.visualiserBars
                from: 10
                to: 120
                stepSize: 2
                onMoved: v => GlobalConfig.services.visualiserBars = v
            }

            SelectRow {
                label: qsTr("Visualizer input")
                subtext: qsTr("Audio the visualizers react to")
                enabled: Config.background.visualiser.enabled
                opacity: enabled ? 1 : 0.5
                menuItems: root.visualiserInputItems
                active: root.visualiserInputItems.find(i => i.value === GlobalConfig.services.visualiserInput)
                onSelected: item => GlobalConfig.services.visualiserInput = item.value
            }

            SelectRow {
                Layout.fillWidth: true
                label: qsTr("GPU")
                subtext: Gpu.name ? qsTr("Monitoring: %1").arg(Gpu.name) : qsTr("Override for GPU type")
                menuOnTop: true
                menuItems: root.gpuItems
                active: root.gpuItems[root.gpuKeyToIndex(GlobalConfig.services.gpuType)]
                onSelected: item => GlobalConfig.services.gpuType = root.gpuValues[root.gpuItems.indexOf(item)]
            }
        }

        SettingsSection {
            title: qsTr("Calendar")

            NavRow {
                icon: "calendar_month"
                label: qsTr("Calendars & agenda")
                status: CalendarEvents.configured ? qsTr("%1 calendar(s)").arg(CalendarEvents.sources.length) : qsTr("No calendar added")
                onClicked: root.nState.openSubPage("calendar")
            }
        }

        SettingsSection {
            title: qsTr("System")

            NavRow {
                icon: "print"
                label: qsTr("Printers")
                status: Launch.kcmAvailable("kcm_printer_manager") ? qsTr("Add and manage printers") : qsTr("Install print-manager to enable printing")
                onClicked: Launch.kcm("kcm_printer_manager")
            }

            NavRow {
                icon: "keyboard_alt"
                label: qsTr("On-screen keyboard")
                status: Launch.kcmAvailable("kcm_virtualkeyboard") ? qsTr("Touch keyboard, activation and layout") : qsTr("Install plasma-desktop to configure it")
                onClicked: Launch.kcm("kcm_virtualkeyboard")
            }

            NavRow {
                icon: "accessibility_new"
                label: qsTr("System accessibility")
                status: qsTr("Screen reader, sticky keys, bounce keys")
                onClicked: Launch.kcm("kcm_access")
            }

            NavRow {
                icon: "lan"
                label: qsTr("System proxy")
                status: Launch.kcmAvailable("kcm_proxy") ? qsTr("HTTP, HTTPS and SOCKS for every KDE application") : qsTr("Install plasma-desktop to set the system proxy")
                onClicked: Launch.kcm("kcm_proxy")
            }

            NavRow {
                icon: "rocket_launch"
                label: qsTr("Startup applications")
                status: Launch.kcmAvailable("kcm_autostart") ? qsTr("What runs when you log in") : qsTr("Install plasma-desktop to manage what starts at log-in")
                onClicked: Launch.kcm("kcm_autostart")
            }
        }
    }
}
