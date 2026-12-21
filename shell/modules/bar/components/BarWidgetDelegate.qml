pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.modules.bar
import qs.modules.bar.components
import qs.modules.bar.components.performance
import qs.modules.bar.components.workspaces

DelegateChooser {
    id: root

    property var bar: null
    property var popouts: bar ? bar.popouts : null

    function applyBoxContext(widget: var): void {
        if (!widget)
            return;

        const context = {
            popouts: root.popouts,
            visibilities: Visibilities.getForActive()
        };
        for (const name in context)
            if (widget.hasOwnProperty(name))
                widget[name] = context[name];
    }

    role: "kind"

    DelegateChoice {
        roleValue: "logo"
        delegate: WrappedLoader {
            sourceComponent: OsIcon {
                bar: root.bar
                registerForLauncher: true
            }
        }
    }
    DelegateChoice {
        roleValue: "workspaces"
        delegate: WrappedLoader {
            sourceComponent: Workspaces {
                bar: root.bar
                screen: root.bar ? root.bar.screen : null
            }
        }
    }
    DelegateChoice {
        roleValue: "appmenu"
        delegate: WrappedLoader {
            sourceComponent: AppMenu {
                bar: root.bar
            }
        }
    }
    DelegateChoice {
        roleValue: "dock"
        delegate: WrappedLoader {
            sourceComponent: Dock {
                bar: root.bar
            }
        }
    }
    DelegateChoice {
        roleValue: "greeter"
        delegate: WrappedLoader {
            sourceComponent: Greeter {
                bar: root.bar
            }
        }
    }
    DelegateChoice {
        roleValue: "tray"
        delegate: WrappedLoader {
            id: trayLoader

            sourceComponent: Tray {
                popouts: root.popouts
                zone: trayLoader.zone
                widgetDelegate: trayLoader.systemTray ? root : null
            }

            Binding on width {
                when: root.bar ? root.bar.isHorizontal : true
                value: trayLoader.implicitWidth
            }

            Behavior on width {
                enabled: trayLoader.barZonePlaced && (root.bar ? root.bar.isHorizontal : true)

                Anim {
                    type: Anim.DefaultSpatial
                }
            }
        }
    }
    DelegateChoice {
        roleValue: "pinnedTray"
        delegate: WrappedLoader {
            id: pinnedLoader

            sourceComponent: PinnedTray {
                popouts: root.popouts
                inStatusPill: pinnedLoader.zone === BarPlacements.trayZone || (root.bar ? root.bar.statusEntriesFor(pinnedLoader.zone).some(entry => entry.id === "pinnedTray") : false)
            }
        }
    }
    DelegateChoice {
        roleValue: "clock"
        delegate: WrappedLoader {
            sourceComponent: Clock {
                bar: root.bar
            }
        }
    }
    DelegateChoice {
        roleValue: "trayItem"
        delegate: WrappedLoader {
            id: trayItemLoader

            readonly property string trayKey: TrayRegistry.keyOfRow(trayItemLoader.id)

            sourceComponent: TrayItem {
                modelData: TrayRegistry.itemOf(trayItemLoader.trayKey)
                popouts: root.popouts
                showBackground: Config.bar.tray.background
            }
        }
    }
    DelegateChoice {
        roleValue: "statusIcons"
        delegate: WrappedLoader {
            id: statusGroupLoader

            sourceComponent: StatusIcons {
                zone: statusGroupLoader.zone
                entries: root.bar ? root.bar.statusEntriesFor(statusGroupLoader.zone) : []
                widgetDelegate: root
            }
        }
    }
    DelegateChoice {
        roleValue: "statusIcon"
        delegate: WrappedLoader {
            id: statusLoader

            sourceComponent: StatusIcon {
                entryId: statusLoader.widgetId
                popouts: root.popouts
                bar: root.bar
                draggable: statusLoader.draggable
            }
        }
    }
    DelegateChoice {
        roleValue: "updateIndicator"
        delegate: WrappedLoader {
            visible: enabled && GlobalConfig.general.checkUpdates
            sourceComponent: UpdateIndicator {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "shellHealth"
        delegate: WrappedLoader {
            sourceComponent: ShellHealthWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfCpu"
        delegate: WrappedLoader {
            visible: enabled && Cpu.name.length > 0
            sourceComponent: PerfCpu {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfMemory"
        delegate: WrappedLoader {
            visible: enabled && Memory.total > 1
            sourceComponent: PerfMemory {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfStorage"
        delegate: WrappedLoader {
            visible: enabled && Storage.disks.length > 0
            sourceComponent: PerfStorage {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfNetwork"
        delegate: WrappedLoader {
            sourceComponent: PerfNetwork {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfGpu"
        delegate: WrappedLoader {
            visible: enabled && Gpu.type !== Gpu.None
            sourceComponent: PerfGpu {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "perfBattery"
        delegate: WrappedLoader {
            visible: enabled && UPower.displayDevice.isLaptopBattery
            sourceComponent: PerfBattery {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "github"
        delegate: WrappedLoader {
            visible: enabled && !GithubStore.tokenMissing
            sourceComponent: GithubActivity {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "media"
        delegate: WrappedLoader {
            visible: enabled && (!Config.bar.media.autoHide || Players.sourcePlayer(Config.bar.media.excludedSources) !== null)
            sourceComponent: Media {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "weather"
        delegate: WrappedLoader {
            sourceComponent: WeatherWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "performance"
        delegate: WrappedLoader {
            sourceComponent: PerformanceWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "shortcuts"
        delegate: WrappedLoader {
            sourceComponent: ShortcutsWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "screencapture"
        delegate: WrappedLoader {
            sourceComponent: ScreenCaptureWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "keepawake"
        delegate: WrappedLoader {
            sourceComponent: KeepAwakeWidget {
                popouts: root.popouts
            }
        }
    }
    DelegateChoice {
        roleValue: "power"
        delegate: WrappedLoader {
            sourceComponent: Power {
                visibilities: root.bar ? root.bar.visibilities : Visibilities.getForActive()
            }
        }
    }
    // Fallback for plugin-provided widgets: DelegateChooser needs a
    // static choice per id, so unknown ids resolve their component at
    // runtime from the plugin registry.
    DelegateChoice {
        delegate: WrappedLoader {
            id: pluginWidget

            // The plugin behind this widget can be loaded again - when one of its settings
            // changes, or by hand. What is on screen was built from the manifest it had before,
            // so it is built again to read the one it has now.
            property bool reloading: false
            readonly property int registryRevision: BarWidgetRegistry.revision

            active: enabled && !pluginWidget.reloading
            source: BarWidgetRegistry.widget(id)?.componentUrl ?? ""

            onRegistryRevisionChanged: {
                pluginWidget.reloading = true;
                Qt.callLater(() => pluginWidget.reloading = false);
            }

            onItemChanged: {
                if (root.bar)
                    root.bar.applyWidgetContext(item);
                else
                    root.applyBoxContext(item);
            }
        }
    }

    component WrappedLoader: Loader {
        id: wrapper

        required enabled
        required property string id
        required property int index

        required property bool systemTray
        required property string zone

        required property bool draggable
        required property string kind
        readonly property string widgetId: id
        readonly property bool dragging: trayDrag.active
        property bool barZonePlaced: false

        asynchronous: false
        // These are for the rows a layout places — the status pill, the expanded inline
        // tray and the box each hand theirs to one. A row of the bar is placed by its
        // BarZone instead, and inside a plain Item these attached properties do nothing.
        Layout.alignment: (root.bar ? root.bar.isHorizontal : true) ? Qt.AlignVCenter : Qt.AlignHCenter
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        Layout.maximumWidth: implicitWidth
        Layout.maximumHeight: implicitHeight
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight

        opacity: wrapper.dragging && TrayDrag.ghost !== null ? 0.35 : 1

        visible: enabled
        active: enabled

        Behavior on x {
            enabled: wrapper.barZonePlaced && ((wrapper.kind !== "dock" && wrapper.kind !== "workspaces") || (wrapper.item?.startupComplete ?? false))

            Anim {
                type: Anim.DefaultSpatial
            }
        }

        Behavior on y {
            enabled: wrapper.barZonePlaced && ((wrapper.kind !== "dock" && wrapper.kind !== "workspaces") || (wrapper.item?.startupComplete ?? false))

            Anim {
                type: Anim.DefaultSpatial
            }
        }

        TrayDragGesture {
            id: trayDrag

            widgetId: wrapper.widgetId
            enabled: wrapper.draggable && !BarWidgets.dragsItself(wrapper.kind)
        }
    }
}
