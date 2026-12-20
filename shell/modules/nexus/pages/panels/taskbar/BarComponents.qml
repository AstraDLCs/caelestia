pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.bar
import qs.modules.bar.components as BarComponents
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property var categoryOrder: ["all", "navigation", "system", "sensors", "utilities", "plugins"]
    readonly property var componentMeta: {
        const meta = {
            "logo": { icon: "rocket_launch", name: qsTr("Logo"), category: "navigation" },
            "workspaces": { icon: "workspaces", name: qsTr("Workspaces"), category: "navigation" },
            "appmenu": { icon: "menu", name: qsTr("App menu"), category: "navigation" },
            "github": {
                icon: "commit",
                name: qsTr("GitHub"),
                category: "utilities",
                available: !BarComponents.GithubStore.tokenMissing,
                unavailableText: qsTr("GitHub token not detected")
            },
            "media": { icon: "graphic_eq", name: qsTr("Now playing"), category: "utilities" },
            "greeter": { icon: "waving_hand", name: qsTr("Greeter"), category: "navigation" },
            "tray": { icon: "expand_more", name: qsTr("System tray"), category: "system" },
            "pinnedTray": { icon: "push_pin", name: qsTr("Pinned tray icons"), category: "system" },
            "updateIndicator": { icon: "update", name: qsTr("Updates"), category: "system" },
            "shellHealth": { icon: "health_and_safety", name: qsTr("Shell health"), category: "system" },
            "clock": { icon: "schedule", name: qsTr("Clock"), category: "system" },
            "statusIcons": { icon: "wifi", name: qsTr("Status icons"), category: "system" },
            "perfCpu": { icon: "memory", name: qsTr("CPU"), category: "sensors", available: Cpu.name.length > 0, unavailableText: qsTr("CPU sensor not detected") },
            "perfMemory": { icon: "memory_alt", name: qsTr("Memory"), category: "sensors" },
            "perfStorage": { icon: "hard_disk", name: qsTr("Storage"), category: "sensors" },
            "perfNetwork": { icon: "swap_vert", name: qsTr("Network"), category: "sensors" },
            "perfGpu": { icon: "desktop_windows", name: qsTr("GPU"), category: "sensors", available: Gpu.type !== Gpu.None, unavailableText: qsTr("GPU not detected") },
            "perfBattery": { icon: "battery_full", name: qsTr("Battery"), category: "sensors", available: UPower.displayDevice.isLaptopBattery, unavailableText: qsTr("Battery not detected") },
            "dock": { icon: "apps", name: qsTr("Dock"), category: "navigation" },
            "power": { icon: "power_settings_new", name: qsTr("Power menu"), category: "utilities" },
            "shortcuts": { icon: "toggle_on", name: qsTr("Shortcuts"), category: "utilities" },
            "screencapture": { icon: "screenshot_region", name: qsTr("Screen Capture"), category: "utilities" },
            "keepawake": { icon: "coffee", name: qsTr("Keep Awake"), category: "utilities" },
            "performance": { icon: "speed", name: qsTr("Performance"), category: "utilities" },
            "weather": { icon: "cloud", name: qsTr("Weather"), category: "utilities" },
            "statusIcon:clipboard": { icon: "content_paste", name: qsTr("Clipboard"), category: "utilities" }
        };

        for (const widget of BarWidgetRegistry.widgets) {
            if (meta[widget.id])
                continue;
            meta[widget.id] = {
                icon: widget.icon ?? "widgets",
                name: widget.name ?? widget.id,
                category: "plugins",
                available: widget.available ?? true,
                unavailableText: widget.unavailableText
            };
        }

        return meta;
    }
    property bool isGlobalDragging: false
    property string globalDragCompId: ""
    property string globalDragSourceList: ""
    property string globalDragHoveredList: ""
    property real globalDragStartY: 0
    property bool libraryDropSettling: false
    property string libraryDropCompId: ""
    property real libraryDropY: 0
    property bool trayExpanded: true
    property bool statusExpanded: true
    property bool saving: false
    readonly property real zonePadding: Tokens.padding.medium
    readonly property real emptyZoneHeight: 72
    property Component panelDelegate: Component {
        BarRowItem {
            allowSublist: true
        }
    }
    property Component childDelegate: Component {
        BarRowItem {
            allowSublist: false
        }
    }

    function categoryMeta(key: string): var {
        if (key === "all")
            return { key: "all", label: qsTr("All"), icon: "apps" };
        if (key === "navigation")
            return { key: "navigation", label: qsTr("Navigation"), icon: "explore" };
        if (key === "system")
            return { key: "system", label: qsTr("System"), icon: "tune" };
        if (key === "sensors")
            return { key: "sensors", label: qsTr("Sensors"), icon: "monitoring" };
        if (key === "utilities")
            return { key: "utilities", label: qsTr("Utilities"), icon: "widgets" };
        if (key === "plugins")
            return { key: "plugins", label: qsTr("Plugins"), icon: "extension" };
        return { key: key, label: key, icon: "widgets" };
    }

    function metaFor(id: string): var {
        if (componentMeta[id])
            return componentMeta[id];
        const iconId = BarWidgets.statusIconId(id);
        if (iconId.length > 0) {
            return {
                icon: BarIconMeta.iconOf(iconId) || "widgets",
                name: BarIconMeta.nameOf(iconId) || iconId,
                category: "system",
                available: true
            };
        }
        return null;
    }

    function getModel(name: string): ListModel {
        if (name === "left") return leftModel;
        if (name === "middle") return middleModel;
        if (name === "right") return rightModel;
        if (name === "tray") return trayModel;
        if (name === "statusIcons") return statusModel;
        if (name === "library") return libraryModel;
        return null;
    }

    function findItemIndex(model: ListModel, compId: string): int {
        if (!model) return -1;
        for (let i = 0; i < model.count; i++) {
            let item = model.get(i);
            if (item && item.compId === compId && !item.isPlaceholder)
                return i;
        }
        return -1;
    }

    function clearPlaceholders(exceptModelName: string): void {
        const listNames = ["left", "middle", "right", "tray", "statusIcons", "library"];
        for (let name of listNames) {
            if (name === exceptModelName) continue;
            let model = getModel(name);
            if (model) {
                for (let i = model.count - 1; i >= 0; i--) {
                    if (model.get(i).isPlaceholder)
                        model.remove(i);
                }
            }
        }
    }

    function clearAllPlaceholders(): void {
        clearPlaceholders("");
    }

    function finishDrag(dragItem: Item): void {
        const draggedId = root.globalDragCompId;
        const srcList = root.globalDragSourceList;
        const hovList = root.globalDragHoveredList;

        root.isGlobalDragging = false;
        root.globalDragCompId = "";
        root.globalDragSourceList = "";
        root.globalDragHoveredList = "";

        if (draggedId !== "" && srcList !== "" && hovList !== "" && srcList !== hovList) {
            const srcModel = root.getModel(srcList);
            const dstModel = root.getModel(hovList);

            if (srcModel && dstModel) {
                if (srcList !== "library" && hovList === "library") {
                    root.libraryDropCompId = draggedId;
                    root.libraryDropY = root.globalDragStartY;
                    root.libraryDropSettling = true;
                    librarySettleAnim.restart();
                }
                const srcIdx = root.findItemIndex(srcModel, draggedId);
                let phIndex = -1;
                for (let i = 0; i < dstModel.count; i++) {
                    if (dstModel.get(i).isPlaceholder) {
                        phIndex = i;
                        break;
                    }
                }

                if (srcIdx !== -1) {
                    srcModel.remove(srcIdx);
                    if (phIndex !== -1) {
                        dstModel.set(phIndex, { compId: draggedId, isPlaceholder: false });
                    } else {
                        dstModel.append({ compId: draggedId, isPlaceholder: false });
                    }
                }
            }
        }

        root.clearAllPlaceholders();
        if (dragItem) {
            dragItem.x = 0;
            dragItem.y = 0;
        }
        save();
    }

    function cancelDrag(dragItem: Item): void {
        root.isGlobalDragging = false;
        root.globalDragCompId = "";
        root.globalDragSourceList = "";
        root.globalDragHoveredList = "";
        root.clearAllPlaceholders();
        if (dragItem) {
            dragItem.x = 0;
            dragItem.y = 0;
        }
    }

    function moveItemToZone(compId: string, targetZone: string): void {
        const listNames = ["left", "middle", "right", "tray", "statusIcons", "library"];
        let foundSource = "";
        let foundIdx = -1;

        for (let name of listNames) {
            let model = getModel(name);
            let idx = findItemIndex(model, compId);
            if (idx !== -1) {
                foundSource = name;
                foundIdx = idx;
                break;
            }
        }

        if (foundIdx === -1 || foundSource === targetZone) return;

        let srcModel = getModel(foundSource);
        let dstModel = getModel(targetZone);
        if (srcModel && dstModel) {
            srcModel.remove(foundIdx);
            dstModel.append({ compId: compId, isPlaceholder: false });
            save();
        }
    }

    function load(): void {
        const entries = BarWidgets.entriesOf(Config.bar);
        leftModel.clear();
        middleModel.clear();
        rightModel.clear();
        trayModel.clear();
        statusModel.clear();
        libraryModel.clear();

        let activeCounts = {};
        const statusGroup = entries.find(entry => entry.id === "statusIcons");
        const statusEnabled = !statusGroup || statusGroup.enabled !== false;
        const statusZone = statusGroup?.zone || "right";

        for (let i = 0; i < entries.length; i++) {
            let entry = entries[i];
            if (entry.id === "spacer") continue;
            if (!BarWidgets.isKnown(entry.id) || TrayRegistry.keyOfRow(entry.id).length > 0) continue;

            activeCounts[entry.id] = (activeCounts[entry.id] || 0) + 1;

            if (entry.enabled) {
                let zone = entry.zone || "left";
                const iconId = BarWidgets.statusIconId(entry.id);
                const inPill = entry.inStatusPill === true || (iconId.length > 0 && entry.inStatusPill !== false && statusEnabled && zone === statusZone);
                if (zone === BarPlacements.trayZone)
                    trayModel.append({ "compId": entry.id, "isPlaceholder": false });
                else if (inPill && statusEnabled)
                    statusModel.append({ "compId": entry.id, "isPlaceholder": false });
                else if (zone === "left")
                    leftModel.append({ "compId": entry.id, "isPlaceholder": false });
                else if (zone === "middle")
                    middleModel.append({ "compId": entry.id, "isPlaceholder": false });
                else if (zone === "right")
                    rightModel.append({ "compId": entry.id, "isPlaceholder": false });
            } else {
                libraryModel.append({ "compId": entry.id, "isPlaceholder": false });
            }
        }

        for (const icon of Config.bar.statusIcons.values ?? []) {
            const id = BarWidgets.statusIconPrefix + icon.id;
            if (activeCounts[id])
                continue;
            activeCounts[id] = 1;
            if (icon.enabled && statusEnabled)
                statusModel.append({ "compId": id, "isPlaceholder": false });
            else
                libraryModel.append({ "compId": id, "isPlaceholder": false });
        }

        for (const id of BarWidgets.ids) {
            if (!activeCounts[id]) {
                if (id === "pinnedTray") {
                    const trayEntry = entries.find(entry => entry.id === "tray");
                    const targetZone = trayEntry && trayEntry.enabled !== false ? (trayEntry.zone || "left") : "right";
                    const targetModel = getModel(targetZone);
                    const trayIdx = findItemIndex(targetModel, "tray");
                    if (trayIdx >= 0)
                        targetModel.insert(trayIdx + 1, { "compId": id, "isPlaceholder": false });
                    else
                        targetModel.append({ "compId": id, "isPlaceholder": false });
                } else {
                    libraryModel.append({ "compId": id, "isPlaceholder": false });
                }
            }
        }
    }

    function resetToDefaults(): void {
        BarPlacements.resetToDefaults();
        load();
    }

    function save(): void {
        let newEntries = [];
        const current = BarWidgets.entriesOf(Config.bar);
        // Tray icon rows are owned by the Tray page: keep them untouched here.
        const trayOverrides = current.filter(entry => TrayRegistry.keyOfRow(entry.id).length > 0);
        let pushedTrayOverrides = false;

        const pushZoneModel = (model, zoneName) => {
            for (let i = 0; i < model.count; i++) {
                if (!model.get(i).isPlaceholder) {
                    const id = model.get(i).compId;
                    if (id === "tray" && !pushedTrayOverrides) {
                        newEntries.push(...trayOverrides);
                        pushedTrayOverrides = true;
                    }
                    newEntries.push({ id: id, enabled: true, zone: zoneName, inStatusPill: false });
                    if (id === "statusIcons") {
                        for (let j = 0; j < statusModel.count; j++) {
                            if (!statusModel.get(j).isPlaceholder) {
                                const childId = statusModel.get(j).compId;
                                newEntries.push({ id: childId, enabled: true, zone: zoneName, inStatusPill: true });
                            }
                        }
                    }
                }
            }
        };

        pushZoneModel(leftModel, "left");
        pushZoneModel(middleModel, "middle");
        pushZoneModel(rightModel, "right");

        for (let i = 0; i < trayModel.count; i++) {
            if (!trayModel.get(i).isPlaceholder) {
                const id = trayModel.get(i).compId;
                newEntries.push({ id: id, enabled: true, zone: BarPlacements.trayZone, inStatusPill: false });
            }
        }

        for (let i = 0; i < libraryModel.count; i++) {
            if (!libraryModel.get(i).isPlaceholder) {
                const id = libraryModel.get(i).compId;
                if (id === "tray" && !pushedTrayOverrides) {
                    newEntries.push(...trayOverrides);
                    pushedTrayOverrides = true;
                }
                newEntries.push({ id: id, enabled: false, zone: BarPlacements.declaredZone(id), inStatusPill: false });
                if (id === "statusIcons") {
                    for (let j = 0; j < statusModel.count; j++) {
                        if (!statusModel.get(j).isPlaceholder) {
                            const childId = statusModel.get(j).compId;
                            newEntries.push({ id: childId, enabled: false, zone: BarPlacements.declaredZone(childId), inStatusPill: true });
                        }
                    }
                }
            }
        }
        if (!pushedTrayOverrides)
            newEntries.push(...trayOverrides);

        const iconDisabled = {};
        for (let i = 0; i < libraryModel.count; i++) {
            const id = libraryModel.get(i).compId;
            const iconId = BarWidgets.statusIconId(id);
            if (iconId.length > 0 && !libraryModel.get(i).isPlaceholder)
                iconDisabled[iconId] = true;
        }
        root.saving = true;
        const values = Config.bar.statusIcons.values ?? [];
        for (let i = 0; i < values.length; i++) {
            const shouldEnable = !iconDisabled[values[i].id];
            if (values[i].enabled !== shouldEnable)
                GlobalConfig.bar.statusIcons.at(i).enabled = shouldEnable;
        }

        BarPlacements.replaceAll(newEntries);
        root.saving = false;
    }

    title: qsTr("Toggle & rearrange")
    isSubPage: true
    scrollable: true

    Component.onCompleted: load()

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.large

        SequentialAnimation {
            id: librarySettleAnim

            PauseAnimation {
                duration: Tokens.anim.durations.expressiveFastSpatial
            }

            ScriptAction {
                script: {
                    root.libraryDropSettling = false;
                    root.libraryDropCompId = "";
                }
            }
        }

        Connections {
            function onEntriesChanged(): void {
                if (!root.saving && !root.isGlobalDragging)
                    root.load();
            }

            target: Config.bar
        }

        Connections {
            function onValuesChanged(): void {
                if (!root.saving && !root.isGlobalDragging)
                    root.load();
            }

            target: Config.bar.statusIcons
        }

        ListModel { id: leftModel }
        ListModel { id: middleModel }
        ListModel { id: rightModel }
        ListModel { id: trayModel }
        ListModel { id: statusModel }
        ListModel { id: libraryModel }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 4
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignTop
            spacing: Tokens.spacing.medium

            Text {
                text: qsTr("Active components")
                font: Tokens.font.title.small
                color: Colours.palette.m3onSurface
            }

            Text {
                text: qsTr("Drag to rearrange or disable")
                font: Tokens.font.body.small
                color: Colours.palette.m3onSurfaceVariant
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: Math.max(root.emptyZoneHeight, leftList.contentHeight + root.zonePadding * 2)
                color: Colours.palette.m3surfaceContainer
                radius: Tokens.rounding.large

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Tokens.padding.small
                    text: qsTr("Left Zone")
                    font: Tokens.font.label.large
                    color: Colours.palette.m3onSurfaceVariant
                    visible: leftModel.count === 0 || (leftModel.count === 1 && leftModel.get(0).isPlaceholder)
                }

                DropArea {
                    anchors.fill: parent
                    keys: ["component"]
                    onEntered: drag => {
                        let sourceItem = drag.source;
                        if (!sourceItem) return;
                        root.globalDragHoveredList = "left";
                        root.clearPlaceholders("left");

                        if (sourceItem.sourceList !== "left") {
                            let hasPlaceholder = false;
                            for (let i = 0; i < leftModel.count; i++) {
                                if (leftModel.get(i).isPlaceholder) {
                                    hasPlaceholder = true;
                                    break;
                                }
                            }
                            if (!hasPlaceholder) {
                                leftModel.append({ compId: root.globalDragCompId, isPlaceholder: true });
                            }
                        }
                    }
                }

                ListView {
                    id: leftList

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    orientation: ListView.Vertical
                    spacing: Tokens.spacing.small
                    model: leftModel
                    clip: true
                    interactive: contentHeight > height
                    move: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    moveDisplaced: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    delegate: root.panelDelegate
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: Math.max(root.emptyZoneHeight, middleList.contentHeight + root.zonePadding * 2)
                color: Colours.palette.m3surfaceContainer
                radius: Tokens.rounding.large

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Tokens.padding.small
                    text: qsTr("Middle Zone")
                    font: Tokens.font.label.large
                    color: Colours.palette.m3onSurfaceVariant
                    visible: middleModel.count === 0 || (middleModel.count === 1 && middleModel.get(0).isPlaceholder)
                }

                DropArea {
                    anchors.fill: parent
                    keys: ["component"]
                    onEntered: drag => {
                        let sourceItem = drag.source;
                        if (!sourceItem) return;
                        root.globalDragHoveredList = "middle";
                        root.clearPlaceholders("middle");

                        if (sourceItem.sourceList !== "middle") {
                            let hasPlaceholder = false;
                            for (let i = 0; i < middleModel.count; i++) {
                                if (middleModel.get(i).isPlaceholder) {
                                    hasPlaceholder = true;
                                    break;
                                }
                            }
                            if (!hasPlaceholder) {
                                middleModel.append({ compId: root.globalDragCompId, isPlaceholder: true });
                            }
                        }
                    }
                }

                ListView {
                    id: middleList

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    orientation: ListView.Vertical
                    spacing: Tokens.spacing.small
                    model: middleModel
                    clip: true
                    interactive: contentHeight > height
                    move: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    moveDisplaced: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    delegate: root.panelDelegate
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: Math.max(root.emptyZoneHeight, rightList.contentHeight + root.zonePadding * 2)
                color: Colours.palette.m3surfaceContainer
                radius: Tokens.rounding.large

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: Tokens.padding.small
                    text: qsTr("Right Zone")
                    font: Tokens.font.label.large
                    color: Colours.palette.m3onSurfaceVariant
                    visible: rightModel.count === 0 || (rightModel.count === 1 && rightModel.get(0).isPlaceholder)
                }

                DropArea {
                    anchors.fill: parent
                    keys: ["component"]
                    onEntered: drag => {
                        let sourceItem = drag.source;
                        if (!sourceItem) return;
                        root.globalDragHoveredList = "right";
                        root.clearPlaceholders("right");

                        if (sourceItem.sourceList !== "right") {
                            let hasPlaceholder = false;
                            for (let i = 0; i < rightModel.count; i++) {
                                if (rightModel.get(i).isPlaceholder) {
                                    hasPlaceholder = true;
                                    break;
                                }
                            }
                            if (!hasPlaceholder) {
                                rightModel.append({ compId: root.globalDragCompId, isPlaceholder: true });
                            }
                        }
                    }
                }

                ListView {
                    id: rightList

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    orientation: ListView.Vertical
                    spacing: Tokens.spacing.small
                    model: rightModel
                    clip: true
                    interactive: contentHeight > height
                    move: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    moveDisplaced: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                    delegate: root.panelDelegate
                }
            }
        }

        LibraryPane {
            id: libraryPane

            Layout.fillWidth: true
            Layout.preferredWidth: 5
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignTop
            libraryModel: libraryModel
            dragLayer: root.flickable.contentItem
            categoryOrder: root.categoryOrder
            categoryMetaFn: root.categoryMeta
            metaFn: root.metaFor
            isGlobalDragging: root.isGlobalDragging
            globalDragCompId: root.globalDragCompId
            globalDragSourceList: root.globalDragSourceList
            globalDragHoveredList: root.globalDragHoveredList
            globalDragY: root.globalDragStartY
            libraryDropSettling: root.libraryDropSettling
            libraryDropCompId: root.libraryDropCompId
            libraryDropY: root.libraryDropY
            activeRowWidth: leftList.width
            onResetRequested: root.resetToDefaults()
            onMoveToZoneRequested: (compId, zone) => root.moveItemToZone(compId, zone)
            onDragStarted: compId => {
                root.globalDragCompId = compId;
                root.globalDragSourceList = "library";
                root.globalDragHoveredList = "library";
            }
            onDragActivated: {
                if (!root.isGlobalDragging)
                    root.isGlobalDragging = true;
            }
            onDragFinished: dragItem => root.finishDrag(dragItem)
            onDragCanceled: dragItem => root.cancelDrag(dragItem)
            onDropHovered: {
                root.globalDragHoveredList = "library";
                root.clearPlaceholders("library");
            }
        }
    }

    component BarRowItem: Item {
        id: delegateWrapper

        property bool allowSublist: true

        required property int index
        required property string compId
        required property bool isPlaceholder

        readonly property var meta: root.metaFor(compId)
        readonly property bool isAvailable: (meta?.available ?? true)
        readonly property string sourceList: {
            if (ListView.view === leftList) return "left";
            if (ListView.view === middleList) return "middle";
            if (ListView.view === rightList) return "right";
            if (ListView.view?.objectName === "trayList") return "tray";
            if (ListView.view?.objectName === "statusList") return "statusIcons";
            return "library";
        }
        readonly property bool isContainerRow: compId === "tray" || compId === "statusIcons"
        readonly property bool containerExpanded: compId === "tray" ? root.trayExpanded : root.statusExpanded
        readonly property int subCount: compId === "tray" ? trayModel.count : (compId === "statusIcons" ? statusModel.count : 0)
        readonly property bool dragEligible: root.isGlobalDragging && root.globalDragSourceList !== compId && BarWidgets.isContainerAllowed(root.globalDragCompId)
        readonly property bool dragRejected: root.isGlobalDragging && isContainerRow && root.globalDragSourceList !== compId && !BarWidgets.isContainerAllowed(root.globalDragCompId)
        property bool rejectedMsgActive: false
        property int rejectedCount: 0
        readonly property bool showSublist: allowSublist && isContainerRow && sourceList !== "library" && !isPlaceholder && ((containerExpanded && subCount > 0 && !dragRejected) || dragEligible)
        readonly property real subListHeight: showSublist && subLoader.item ? subLoader.item.height + Tokens.spacing.small : 0
        readonly property bool isDraggingThis: activeDragArea.drag.active
        property real dragStartX: 0
        property real dragStartY: 0

        width: ListView.view ? ListView.view.width : 0
        height: (root.isGlobalDragging && root.globalDragSourceList === sourceList && root.globalDragCompId === compId && root.globalDragHoveredList !== sourceList) ? 0 : (50 + subListHeight)
        visible: height > 0
        z: isDraggingThis ? 100 : 1

        Behavior on height { Anim { type: Anim.FastSpatial } }

        Timer {
            id: rejectedTimer

            interval: 3000
            onTriggered: delegateWrapper.rejectedMsgActive = false
        }

        Timer {
            id: rejectedWindowTimer

            interval: 5000
            onTriggered: delegateWrapper.rejectedCount = 0
        }

        DropArea {
            id: rowDropArea

            function handleDrag(drag): void {
                let sourceItem = drag.source;
                if (!sourceItem) return;
                if ((sourceList === "tray" || sourceList === "statusIcons") && !BarWidgets.isContainerAllowed(sourceItem.compId)) return;

                root.globalDragHoveredList = sourceList;

                let to = delegateWrapper.index;
                let targetModel = root.getModel(sourceList);
                if (!targetModel) return;

                if (sourceItem.sourceList === sourceList) {
                    const from = root.findItemIndex(targetModel, root.globalDragCompId);
                    if (from === -1) return;

                    const belowMiddle = drag.y > delegateWrapper.height / 2;
                    const insertAt = to + (belowMiddle ? 1 : 0);
                    let target = from < insertAt ? insertAt - 1 : insertAt;
                    target = Math.max(0, Math.min(targetModel.count - 1, target));
                    if (target !== from) targetModel.move(from, target, 1);
                } else {
                    let phIndex = -1;
                    for (let i = 0; i < targetModel.count; i++) {
                        if (targetModel.get(i).isPlaceholder) {
                            phIndex = i;
                            break;
                        }
                    }
                    if (phIndex !== -1 && to !== -1 && phIndex !== to) {
                        targetModel.move(phIndex, to, 1);
                    }
                }
            }

            anchors.fill: parent
            keys: ["component"]

            onEntered: drag => {
                if (delegateWrapper.dragRejected && !rejectedTimer.running) {
                    delegateWrapper.rejectedCount++;
                    rejectedWindowTimer.restart();
                    if (delegateWrapper.rejectedCount >= 3) {
                        delegateWrapper.rejectedCount = 0;
                        rejectedWindowTimer.stop();
                        delegateWrapper.rejectedMsgActive = true;
                        rejectedTimer.start();
                    }
                }
                handleDrag(drag);
            }
            onPositionChanged: drag => handleDrag(drag)
        }

        Item {
            id: activeDelegate

            readonly property bool morphToLibrary: delegateWrapper.isDraggingThis && root.globalDragHoveredList === "library"

            width: delegateWrapper.width
            height: 50
            scale: 1.0
            Drag.active: activeDragArea.drag.active
            Drag.source: delegateWrapper
            Drag.hotSpot.x: width / 2
            Drag.hotSpot.y: height / 2
            Drag.keys: ["component"]
            states: State {
                when: activeDragArea.drag.active

                ParentChange {
                    target: activeDelegate
                    parent: root.flickable.contentItem
                    x: delegateWrapper.dragStartX
                    y: delegateWrapper.dragStartY
                }
                PropertyChanges { target: activeDelegate; scale: NexusStyle.dragScale }
            }

            Behavior on scale { Anim { type: Anim.FastSpatial } }

            ToolTip.visible: delegateWrapper.rejectedMsgActive
            ToolTip.text: qsTr("Non supported item")

            ConnectedRect {
                id: activeVisual

                anchors.centerIn: parent
                width: activeDelegate.morphToLibrary ? libraryPane.cardWidth : activeDelegate.width
                height: activeDelegate.morphToLibrary ? 54 : activeDelegate.height
                radius: activeDelegate.morphToLibrary ? Tokens.rounding.large : Tokens.rounding.medium
                color: isPlaceholder ? "transparent" : (sourceList !== "library" ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainerLowest)
                border.width: isPlaceholder ? 1 : 0
                border.color: Colours.palette.m3outline
                opacity: isPlaceholder ? 0.2 : (delegateWrapper.isAvailable ? 1.0 : 0.6)

                Behavior on width { Anim { type: Anim.FastSpatial } }
                Behavior on height { Anim { type: Anim.FastSpatial } }
                Behavior on radius { Anim { type: Anim.FastSpatial } }
            }

            MouseArea {
                id: activeDragArea

                anchors.fill: parent
                hoverEnabled: true
                drag.target: activeDelegate
                drag.axis: Drag.XAndYAxis
                cursorShape: Qt.PointingHandCursor
                enabled: !isPlaceholder

                onPressed: {
                    const start = activeDelegate.mapToItem(root.flickable.contentItem, 0, 0);
                    delegateWrapper.dragStartX = start.x;
                    delegateWrapper.dragStartY = start.y;
                    root.globalDragStartY = start.y;
                    root.globalDragCompId = compId;
                    root.globalDragSourceList = sourceList;
                    root.globalDragHoveredList = sourceList;
                }

                onPositionChanged: {
                    if (activeDragArea.drag.active && !root.isGlobalDragging) {
                        root.isGlobalDragging = true;
                    }
                }

                onReleased: root.finishDrag(activeDelegate)

                onCanceled: root.cancelDrag(activeDelegate)
            }

            StateLayer {
                anchors.fill: activeVisual
                radius: activeVisual.radius
                acceptedButtons: Qt.NoButton
                color: Colours.palette.m3onSurface
                opacity: activeDragArea.containsMouse && !isPlaceholder && !isDraggingThis ? 0.08 : 0

                Behavior on opacity { Anim { type: Anim.FastEffects } }
            }

            RowLayout {
                anchors.fill: activeVisual
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small
                visible: !isPlaceholder

                MaterialIcon {
                    text: delegateWrapper.meta?.icon ?? "widgets"
                    color: sourceList !== "library" ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                }

                Text {
                    Layout.fillWidth: true
                    text: {
                        const base = delegateWrapper.meta?.name ?? compId;
                        if (delegateWrapper.isAvailable)
                            return base;
                        const reason = delegateWrapper.meta?.unavailableText ?? qsTr("Not detected");
                        return `${base} (${reason})`;
                    }
                    font: Tokens.font.body.small
                    color: sourceList !== "library" ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }

                IconButton {
                    visible: delegateWrapper.isContainerRow && sourceList !== "library" && !isPlaceholder && delegateWrapper.subCount > 0
                    icon: delegateWrapper.containerExpanded ? "expand_less" : "expand_more"
                    type: IconButton.Text
                    ToolTip.text: delegateWrapper.containerExpanded ? qsTr("Collapse items") : qsTr("Expand items")
                    ToolTip.visible: hovered
                    onClicked: {
                        if (compId === "tray")
                            root.trayExpanded = !root.trayExpanded;
                        else
                            root.statusExpanded = !root.statusExpanded;
                    }
                }

                IconButton {
                    visible: sourceList === "library"
                    icon: "add"
                    type: IconButton.Text
                    ToolTip.text: qsTr("Add to right zone")
                    ToolTip.visible: hovered
                    onClicked: root.moveItemToZone(compId, "right")
                }

                IconButton {
                    visible: sourceList !== "library"
                    icon: "close"
                    type: IconButton.Text
                    ToolTip.text: qsTr("Disable component")
                    ToolTip.visible: hovered
                    onClicked: root.moveItemToZone(compId, "library")
                }

                MaterialIcon {
                    text: "drag_indicator"
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }

        Loader {
            id: subLoader

            anchors.top: activeDelegate.bottom
            anchors.topMargin: Tokens.spacing.small
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Tokens.padding.large
            active: delegateWrapper.showSublist
            visible: active

            sourceComponent: Component {
                StyledRect {
                    readonly property string containerKey: compId
                    readonly property var subModel: containerKey === "tray" ? trayModel : statusModel
                    readonly property bool dragActive: root.isGlobalDragging && root.globalDragSourceList !== containerKey
                    readonly property bool dragAllowed: dragActive && BarWidgets.isContainerAllowed(root.globalDragCompId)
                    readonly property bool dragHovered: subDropArea.containsDrag || root.globalDragHoveredList === containerKey

                    width: subLoader.width
                    height: Math.max(56, subListView.contentHeight + Tokens.padding.small * 2)
                    radius: Tokens.rounding.medium
                    color: dragAllowed && dragHovered ? Qt.alpha(Colours.palette.m3primaryContainer, 0.25) : Colours.palette.m3surfaceContainerLowest
                    border.width: dragAllowed ? (dragHovered ? 2 : 1) : 1
                    border.color: dragAllowed ? (dragHovered ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3primary, 0.45)) : Qt.alpha(Colours.palette.m3outlineVariant, 0.25)

                    Behavior on border.color { Anim { type: Anim.FastEffects } }
                    Behavior on color { Anim { type: Anim.FastEffects } }

                    Text {
                        anchors.centerIn: parent
                        text: containerKey === "tray" ? qsTr("Drop here for System tray") : qsTr("Drop here for Status icons")
                        font: Tokens.font.label.small
                        color: dragAllowed ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        visible: subModel.count === 0 || (subModel.count === 1 && subModel.get(0).isPlaceholder)
                    }

                    DropArea {
                        id: subDropArea

                        anchors.fill: parent
                        keys: ["component"]
                        onEntered: drag => {
                            let sourceItem = drag.source;
                            if (!sourceItem || !BarWidgets.isContainerAllowed(sourceItem.compId)) return;
                            root.globalDragHoveredList = containerKey;
                            root.clearPlaceholders(containerKey);

                            if (sourceItem.sourceList !== containerKey) {
                                let hasPlaceholder = false;
                                for (let i = 0; i < subModel.count; i++) {
                                    if (subModel.get(i).isPlaceholder) {
                                        hasPlaceholder = true;
                                        break;
                                    }
                                }
                                if (!hasPlaceholder) {
                                    subModel.append({ compId: root.globalDragCompId, isPlaceholder: true });
                                }
                            }
                        }
                    }

                    ListView {
                        id: subListView

                        objectName: containerKey === "tray" ? "trayList" : "statusList"
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        orientation: ListView.Vertical
                        spacing: Tokens.spacing.small
                        model: subModel
                        clip: true
                        interactive: false
                        move: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                        moveDisplaced: Transition { Anim { properties: "y"; type: Anim.FastSpatial } }
                        delegate: root.childDelegate
                    }
                }
            }
        }
    }
}
