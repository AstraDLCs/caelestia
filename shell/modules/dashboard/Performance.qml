pragma ComponentBehavior: Bound

import "performance"
import "performance/names.js" as Names
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Components
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property bool compact: false
    property bool showProcesses: false

    implicitWidth: placeholder.active ? Tokens.sizes.dashboard.perfPlaceholderWidth : content.implicitWidth
    implicitHeight: placeholder.active ? placeholder.implicitHeight + Tokens.padding.extraLarge * 2 : content.implicitHeight

    Component.onCompleted: UsageHistory.refCount++
    Component.onDestruction: UsageHistory.refCount--

    Loader {
        id: placeholder

        anchors.centerIn: parent
        active: !Config.dashboard.performance.showCpu && !(Config.dashboard.performance.showGpu && Gpu.type !== Gpu.None) && !Config.dashboard.performance.showMemory && !Config.dashboard.performance.showStorage && !Config.dashboard.performance.showNetwork && !(UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery)
        asynchronous: true

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "tune"
                fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.topMargin: -Tokens.spacing.small
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("No widgets enabled")
                font: Tokens.font.title.large
                color: Colours.palette.m3onSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Enable widgets in the dashboard settings")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }

    RowLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium
        visible: !placeholder.active

        ColumnLayout {
            id: mainColumn

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            RowLayout {
                visible: ProcessList.enabled && (cpuCard.active || gpuCard.active)
                spacing: Tokens.spacing.medium

                ButtonRow {
                    spacing: Tokens.spacing.extraSmall

                    TextButton {
                        type: TextButton.Tonal
                        text: qsTr("Overview")
                        checked: !root.showProcesses

                        onClicked: root.showProcesses = false
                    }

                    TextButton {
                        type: TextButton.Tonal
                        text: qsTr("Processes")
                        checked: root.showProcesses

                        onClicked: root.showProcesses = true
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                ButtonRow {
                    spacing: Tokens.spacing.extraSmall
                    opacity: root.showProcesses ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity {
                        Anim {}
                    }

                    TextButton {
                        type: TextButton.Tonal
                        text: qsTr("CPU")
                        checked: ProcessList.sortBy === "cpu"

                        onClicked: ProcessList.sortBy = "cpu"
                    }

                    TextButton {
                        type: TextButton.Tonal
                        text: qsTr("Memory")
                        checked: ProcessList.sortBy === "memory"

                        onClicked: ProcessList.sortBy = "memory"
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: heroRow.implicitHeight
                visible: cpuCard.active || gpuCard.active

                RowLayout {
                    id: heroRow

                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: Tokens.spacing.medium
                    opacity: root.showProcesses ? 0 : 1
                    enabled: !root.showProcesses

                    Behavior on opacity {
                        Anim {}
                    }

                    WrappedLoader {
                        id: cpuCard

                        active: Config.dashboard.performance.showCpu

                        sourceComponent: HeroCard {
                            cardWidth: root.compact ? 340 : Tokens.sizes.dashboard.perfHeroCardWidth
                            icon: "memory"
                            label: qsTr("CPU")
                            subLabel: Names.clean(Cpu.name)
                            usage: Cpu.percentage
                            temperature: Cpu.temperature
                            accent: Colours.palette.m3primary
                            history: UsageHistory.cpu
                            active: !root.showProcesses

                            ServiceRef {
                                service: Cpu
                            }
                        }
                    }

                    WrappedLoader {
                        id: gpuCard

                        active: Config.dashboard.performance.showGpu && Gpu.type !== Gpu.None

                        sourceComponent: HeroCard {
                            cardWidth: root.compact ? 340 : Tokens.sizes.dashboard.perfHeroCardWidth
                            icon: "desktop_windows"
                            label: qsTr("GPU")
                            subLabel: Names.clean(Gpu.name) || (Gpu.detecting ? qsTr("Detecting GPU...") : qsTr("None"))
                            usage: Gpu.percentage
                            temperature: Gpu.temperature
                            accent: Colours.palette.m3secondary
                            history: UsageHistory.gpu
                            active: !root.showProcesses

                            ServiceRef {
                                service: Gpu
                            }
                        }
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: root.showProcesses && ProcessList.enabled

                    sourceComponent: ProcessCard {}
                }
            }

            RowLayout {
                spacing: Tokens.spacing.medium
                visible: storageCard.active || networkCard.active || memoryCard.active

                WrappedLoader {
                    id: storageCard

                    active: Config.dashboard.performance.showStorage
                    sourceComponent: StorageCard {}
                }

                WrappedLoader {
                    id: networkCard

                    active: Config.dashboard.performance.showNetwork
                    sourceComponent: NetworkCard {
                        cardWidth: root.compact ? 300 : Tokens.sizes.dashboard.perfNetworkCardWidth
                    }
                }

                WrappedLoader {
                    id: memoryCard

                    active: Config.dashboard.performance.showMemory
                    sourceComponent: MemoryCard {}
                }
            }
        }

        WrappedLoader {
            Layout.fillWidth: false
            active: UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
            sourceComponent: BatteryTank {}
        }
    }

    component WrappedLoader: Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: active
    }
}
