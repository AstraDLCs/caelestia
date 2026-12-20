pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property list<MenuItem> dashboardShapeItems: [
        MenuItem {
            property int value: MaterialShape.Circle

            text: qsTr("Circle")
        },
        MenuItem {
            property int value: MaterialShape.Square

            text: qsTr("Square")
        },
        MenuItem {
            property int value: MaterialShape.Pill

            text: qsTr("Pill")
        },
        MenuItem {
            property int value: MaterialShape.Diamond

            text: qsTr("Diamond")
        },
        MenuItem {
            property int value: MaterialShape.ClamShell

            text: qsTr("Clam Shell")
        },
        MenuItem {
            property int value: MaterialShape.Pentagon

            text: qsTr("Pentagon")
        },
        MenuItem {
            property int value: MaterialShape.Gem

            text: qsTr("Gem")
        },
        MenuItem {
            property int value: MaterialShape.Cookie4Sided

            text: qsTr("Cookie 4-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie6Sided

            text: qsTr("Cookie 6-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie7Sided

            text: qsTr("Cookie 7-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie9Sided

            text: qsTr("Cookie 9-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie12Sided

            text: qsTr("Cookie 12-Sided")
        }
    ]

    readonly property list<MenuItem> mediaVisualItems: [
        MenuItem {
            property int value: DashboardMediaVisual.None

            text: qsTr("None")
        },
        MenuItem {
            property int value: DashboardMediaVisual.Media

            text: qsTr("Custom media")
        },
        MenuItem {
            property int value: DashboardMediaVisual.Shapes

            text: qsTr("Shapes")
        },
        MenuItem {
            property int value: DashboardMediaVisual.Vinyl

            text: qsTr("Vinyl")
        }
    ]

    title: qsTr("Dashboard")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            spacing: Tokens.spacing.medium

            ToggleCard {
                icon: "dashboard"
                title: qsTr("Dashboard")
                subtitle: qsTr("Top-edge drawer with clock, media, performance, and utilities")
                active: Config.dashboard.enabled
                onToggled: GlobalConfig.dashboard.enabled = !Config.dashboard.enabled

                IconButton {
                    id: dashboardSettingsBtn

                    Layout.alignment: Qt.AlignVCenter
                    icon: "settings"
                    type: IconButton.Tonal
                    onClicked: root.nState.openSubPage("dashboardSettings")

                    Tooltip {
                        target: dashboardSettingsBtn
                        text: qsTr("Dashboard settings")
                    }
                }
            }
        }

        SettingsSection {
            title: qsTr("Tabs")
            enabled: Config.dashboard.enabled
            disabledReason: qsTr("Turn on Dashboard above to change these.")

            MultiTabRow {
                id: tabsRow

                icon: "tab"
                label: qsTr("Tab settings")
                subtext: qsTr("Visibility and options for configurable dashboard tabs")
                showReset: true
                tabs: [
                    { id: "dash", label: qsTr("Dash"), icon: "dashboard", config: Config.dashboard, globalConfig: GlobalConfig.dashboard },
                    { id: "media", label: qsTr("Media"), icon: "music_note", config: Config.dashboard, globalConfig: GlobalConfig.dashboard },
                    { id: "performance", label: qsTr("Performance"), icon: "monitoring", config: Config.dashboard, globalConfig: GlobalConfig.dashboard }
                ]
                resetProperties: [
                    { dash: "showDashboard", media: "showMedia", performance: "showPerformance" },
                    { tab: "dash", prop: "profilePicShape" },
                    { tab: "dash", prop: "showClockSeconds" },
                    { tab: "dash", prop: "mediaVisual" },
                    { tab: "dash", prop: "colorizeMediaGif" },
                    { tab: "dash", node: Config.paths, globalNode: GlobalConfig.paths, prop: "mediaGif" },
                    { tab: "media", prop: "ambientColor" },
                    { tab: "media", prop: "ambientOpacity" },
                    { tab: "media", prop: "mediaUpdateInterval" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showBattery" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showGpu" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showCpu" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showMemory" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showStorage" },
                    { tab: "performance", node: Config.dashboard.performance, globalNode: GlobalConfig.dashboard.performance, prop: "showNetwork" },
                    { tab: "performance", prop: "resourceUpdateInterval" }
                ]

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: tabsRow.activeTab === "dash"
                    spacing: Tokens.spacing.extraSmall

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Enable Tab")
                        reset: ({ node: GlobalConfig.dashboard, setting: "showDashboard" })
                        checked: Config.dashboard.showDashboard
                        onToggled: GlobalConfig.dashboard.showDashboard = checked
                    }

                    SelectRow {
                        Layout.fillWidth: true
                        label: qsTr("Profile picture shape")
                        fallbackIcon: "person"
                        fallbackText: qsTr("Pill")
                        active: {
                            for (let i = 0; i < dashboardShapeItems.length; i++) {
                                if (dashboardShapeItems[i].value === GlobalConfig.dashboard.profilePicShape)
                                    return dashboardShapeItems[i];
                            }
                            return dashboardShapeItems[0];
                        }
                        menuItems: dashboardShapeItems
                        onSelected: item => {
                            GlobalConfig.dashboard.profilePicShape = item.value;
                        }
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Show clock seconds")
                        reset: ({ node: GlobalConfig.dashboard, setting: "showClockSeconds" })
                        checked: Config.dashboard.showClockSeconds
                        onToggled: GlobalConfig.dashboard.showClockSeconds = checked
                    }

                    SelectRow {
                        Layout.fillWidth: true
                        label: qsTr("Media player flair")
                        fallbackIcon: "music_note"
                        fallbackText: qsTr("Custom media")
                        menuItems: root.mediaVisualItems
                        active: {
                            for (let i = 0; i < root.mediaVisualItems.length; i++) {
                                if (root.mediaVisualItems[i].value === Config.dashboard.mediaVisual)
                                    return root.mediaVisualItems[i];
                            }
                            return root.mediaVisualItems[1];
                        }
                        onSelected: item => {
                            GlobalConfig.dashboard.mediaVisual = item.value;
                            GlobalConfig.save();
                        }
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        visible: Config.dashboard.mediaVisual === DashboardMediaVisual.Media
                        text: qsTr("Recolor custom media")
                        reset: ({ node: GlobalConfig.dashboard, setting: "colorizeMediaGif" })
                        checked: Config.dashboard.colorizeMediaGif
                        onToggled: GlobalConfig.dashboard.colorizeMediaGif = checked
                    }

                    NavRow {
                        Layout.fillWidth: true
                        visible: Config.dashboard.mediaVisual === DashboardMediaVisual.Media
                        icon: "perm_media"
                        label: qsTr("Media file")
                        status: Config.paths.mediaGif ? Config.paths.mediaGif.split("/").pop() : qsTr("Select a media file...")
                        reset: ({ node: GlobalConfig.paths, setting: "mediaGif" })
                        onClicked: mediaGifDialog.open()

                        FileDialog {
                            id: mediaGifDialog

                            title: qsTr("Media file")
                            filterLabel: qsTr("Media files (Images, GIFs, Videos)")
                            filters: [...Images.validImageExtensions, ...Images.validVideoExtensions]
                            onAccepted: path => {
                                GlobalConfig.paths.mediaGif = path;
                                GlobalConfig.save();
                            }
                        }
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Welcome message")
                        reset: ({ node: GlobalConfig.dashboard, setting: "showKdeSplash" })
                        checked: Config.dashboard.showKdeSplash
                        onToggled: GlobalConfig.dashboard.showKdeSplash = checked
                    }

                    TextFieldRow {
                        Layout.fillWidth: true
                        visible: Config.dashboard.showKdeSplash
                        label: qsTr("Welcome message text")
                        placeholderText: qsTr("Blank for default")
                        value: Config.dashboard.welcomeMessage
                        onEditingFinished: text => {
                            GlobalConfig.dashboard.welcomeMessage = text;
                            GlobalConfig.save();
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: tabsRow.activeTab === "media"
                    spacing: Tokens.spacing.extraSmall

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Enable Tab")
                        reset: ({ node: GlobalConfig.dashboard, setting: "showMedia" })
                        checked: Config.dashboard.showMedia
                        onToggled: GlobalConfig.dashboard.showMedia = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: !Colours.light ? qsTr("Ambient color glow") : qsTr("Ambient color glow unavailable in light mode")
                        reset: ({ node: GlobalConfig.dashboard, setting: "ambientColor" })
                        checked: Config.dashboard.ambientColor
                        enabled: !Colours.light
                        onToggled: GlobalConfig.dashboard.ambientColor = checked
                    }

                    StepperRow {
                        label: qsTr("Glow opacity")
                        reset: ({ node: GlobalConfig.dashboard, setting: "ambientOpacity" })
                        value: Config.dashboard.ambientOpacity
                        from: 0
                        to: 1
                        stepSize: 0.05
                        enabled: Config.dashboard.ambientColor && !Colours.light
                        opacity: enabled ? 1 : 0.5
                        onMoved: v => GlobalConfig.dashboard.ambientOpacity = v
                    }

                    StepperRow {
                        label: qsTr("Update interval")
                        subtext: qsTr("Milliseconds")
                        reset: ({ node: GlobalConfig.dashboard, setting: "mediaUpdateInterval" })
                        value: GlobalConfig.dashboard.mediaUpdateInterval
                        from: 100
                        to: 2000
                        stepSize: 50
                        onMoved: v => GlobalConfig.dashboard.mediaUpdateInterval = v
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: tabsRow.activeTab === "performance"
                    spacing: Tokens.spacing.extraSmall

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Enable Tab")
                        reset: ({ node: GlobalConfig.dashboard, setting: "showPerformance" })
                        checked: Config.dashboard.showPerformance
                        onToggled: GlobalConfig.dashboard.showPerformance = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Battery")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showBattery" })
                        checked: Config.dashboard.performance.showBattery
                        onToggled: GlobalConfig.dashboard.performance.showBattery = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("GPU")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showGpu" })
                        checked: Config.dashboard.performance.showGpu
                        onToggled: GlobalConfig.dashboard.performance.showGpu = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("CPU")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showCpu" })
                        checked: Config.dashboard.performance.showCpu
                        onToggled: GlobalConfig.dashboard.performance.showCpu = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Memory")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showMemory" })
                        checked: Config.dashboard.performance.showMemory
                        onToggled: GlobalConfig.dashboard.performance.showMemory = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Storage")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showStorage" })
                        checked: Config.dashboard.performance.showStorage
                        onToggled: GlobalConfig.dashboard.performance.showStorage = checked
                    }

                    ToggleRow {
                        Layout.fillWidth: true
                        text: qsTr("Network")
                        reset: ({ node: GlobalConfig.dashboard.performance, setting: "showNetwork" })
                        checked: Config.dashboard.performance.showNetwork
                        onToggled: GlobalConfig.dashboard.performance.showNetwork = checked
                    }

                    StepperRow {
                        label: qsTr("Update interval")
                        subtext: qsTr("Seconds")
                        reset: ({ node: GlobalConfig.dashboard, setting: "resourceUpdateInterval" })
                        value: GlobalConfig.dashboard.resourceUpdateInterval / 1000
                        from: 0.5
                        to: 10
                        stepSize: 0.5
                        onMoved: v => GlobalConfig.dashboard.resourceUpdateInterval = Math.round(v * 1000)
                    }
                }
            }
        }
    }
}
