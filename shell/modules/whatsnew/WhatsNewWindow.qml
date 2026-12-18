pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.Blobs
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus

FloatingWindow {
    id: root

    readonly property var entries: entriesModel.list
    readonly property var history: entriesModel.list.slice().sort((a, b) => b.revision - a.revision)
    readonly property int unreadCount: entriesModel.list.filter(entry => !root.acknowledged.includes(entry.revision)).length
    readonly property string latestRelease: root.history.length > 0 ? root.history[0].version : ""
    readonly property int latestCount: root.latestRelease ? root.entries.filter(entry => entry.version === root.latestRelease).length : 0
    readonly property string releaseNotesUrl: {
        const base = CUtils.version.split("-")[0] || root.latestRelease;
        return base ? `https://github.com/caelestia-kde/caelestia/releases/tag/v${base}` : "";
    }
    readonly property var heroEntry: {
        if (root.history.length === 0)
            return null;
        const latest = root.history.filter(entry => entry.version === root.latestRelease);
        const marked = latest.find(entry => entry.featured === true);
        return marked ?? latest[0] ?? null;
    }
    readonly property var categoryOrder: ["new", "improved", "fixed", "update"]
    readonly property bool windowWide: root.width >= 760
    property string filterKey: "all"
    readonly property string activeFilter: root.filterKey === "all" || root.categoryCount(root.filterKey) > 0 ? root.filterKey : "all"
    readonly property bool heroVisible: root.heroEntry !== null && (root.activeFilter === "all" || root.categoryKey(root.heroEntry) === root.activeFilter)
    readonly property var groups: root.buildGroups()
    readonly property var filterModels: root.buildFilterModels()
    readonly property var currentScreen: root.screen ? root.screen : (Screens.screens[0] ?? Quickshell.screens[0] ?? null)
    readonly property real screenWidth: root.currentScreen && root.currentScreen.width ? root.currentScreen.width : 860
    readonly property real screenHeight: root.currentScreen && root.currentScreen.height ? root.currentScreen.height : 700
    readonly property real blobSmoothing: Tokens.rounding.medium
    readonly property string versionNumber: root.latestRelease || (CUtils.version ? String(CUtils.version).split("-")[0] : "")
    readonly property string subtitleText: {
        const parts = [];
        if (root.versionNumber)
            parts.push(qsTr("Version %1").arg(root.versionNumber));
        const date = root.releaseDate(root.latestRelease);
        if (date)
            parts.push(date);
        if (root.latestCount > 0)
            parts.push(qsTr("%1 changes").arg(root.latestCount));
        return parts.join(" \u00b7 ");
    }

    property var acknowledged: []
    property bool showAfterUpdate: true
    property bool stateResolved: false
    property bool resolved: false
    property bool loaded: false
    property bool shown: false
    property bool hasAnimated: true
    property bool headerEntered: true
    property bool heroEntered: true
    property bool listEntered: true
    property bool animateReveal: false
    property string expandedId: ""
    property var initialState: null

    signal dismissed()

    function isUnread(entry: var): bool {
        return !root.acknowledged.includes(entry.revision);
    }

    function isVideo(url: var): bool {
        if (!url)
            return false;
        const lower = String(url).toLowerCase();
        return lower.endsWith(".mp4") || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".avi") || lower.endsWith(".mov");
    }

    function categoryKey(entry: var): string {
        if (!entry || !entry.category)
            return "update";
        const key = String(entry.category);
        return key === "new" || key === "improved" || key === "fixed" ? key : "update";
    }

    function categoryInfo(key: string): var {
        switch (key) {
        case "new":
            return {
                "key": "new",
                "label": qsTr("New"),
                "icon": "auto_awesome",
                "container": Colours.palette.m3primaryContainer,
                "onContainer": Colours.palette.m3onPrimaryContainer
            };
        case "improved":
            return {
                "key": "improved",
                "label": qsTr("Improved"),
                "icon": "trending_up",
                "container": Colours.palette.m3secondaryContainer,
                "onContainer": Colours.palette.m3onSecondaryContainer
            };
        case "fixed":
            return {
                "key": "fixed",
                "label": qsTr("Fixed"),
                "icon": "build_circle",
                "container": Colours.palette.m3tertiaryContainer,
                "onContainer": Colours.palette.m3onTertiaryContainer
            };
        default:
            return {
                "key": "update",
                "label": qsTr("Update"),
                "icon": "campaign",
                "container": Colours.palette.m3surfaceContainerHighest,
                "onContainer": Colours.palette.m3onSurfaceVariant
            };
        }
    }

    function categoryCount(key: string): int {
        return root.entries.filter(entry => root.categoryKey(entry) === key).length;
    }

    function buildFilterModels(): var {
        const models = [{
            "key": "all",
            "label": qsTr("All"),
            "icon": "apps",
            "count": root.entries.length
        }];
        for (const key of root.categoryOrder) {
            const count = root.categoryCount(key);
            if (count > 0) {
                const info = root.categoryInfo(key);
                models.push({
                    "key": key,
                    "label": info.label,
                    "icon": info.icon,
                    "count": count
                });
            }
        }
        return models;
    }

    function buildGroup(version: string, isLatest: bool): var {
        const all = root.history.filter(entry => entry.version === version);
        let items = all;
        if (isLatest && root.heroEntry)
            items = items.filter(entry => entry.id !== root.heroEntry.id);
        if (root.activeFilter !== "all")
            items = items.filter(entry => root.categoryKey(entry) === root.activeFilter);
        const sections = [];
        for (const key of root.categoryOrder) {
            const entries = items.filter(entry => root.categoryKey(entry) === key);
            if (entries.length > 0)
                sections.push({
                    "key": key,
                    "info": root.categoryInfo(key),
                    "entries": entries
                });
        }
        return {
            "version": version,
            "date": root.releaseDate(version),
            "count": all.length,
            "sections": sections
        };
    }

    function buildGroups(): var {
        const versions = [];
        for (const entry of root.history) {
            if (!versions.includes(entry.version))
                versions.push(entry.version);
        }
        return versions.map((version, idx) => root.buildGroup(version, idx === 0));
    }

    function releaseDate(version: var): string {
        for (const entry of root.entries) {
            if (entry.version !== version)
                continue;
            if (!entry.date)
                break;
            const parts = String(entry.date).split("-");
            if (parts.length !== 3)
                return String(entry.date);
            return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2])).toLocaleDateString(Time.locale, "d MMM yyyy");
        }
        return "";
    }

    function acknowledge(revisions: var): void {
        const next = root.acknowledged.slice();
        for (const revision of revisions)
            if (!next.includes(revision))
                next.push(revision);
        if (next.length === root.acknowledged.length)
            return;
        root.acknowledged = next;
        root.saveState();
    }

    function acknowledgeAll(): void {
        root.acknowledge(root.entries.map(entry => entry.revision));
    }

    function togglePreview(entry: var, card: var): void {
        if (!entry)
            return;
        root.acknowledge([entry.revision]);
        const willExpand = root.expandedId !== entry.id;
        root.expandedId = willExpand ? entry.id : "";
        if (willExpand && card) {
            expandRevealTimer.target = card;
            expandRevealTimer.restart();
        }
    }

    function openEntrySettings(entry: var): void {
        if (!entry || entry.settingsPage === undefined || entry.settingsPage === null || entry.settingsPage === "")
            return;
        root.acknowledge([entry.revision]);
        const pageKey = entry.settingsPage;
        const subPage = entry.settingsSubPage ?? PageRegistry.defaultSubPageForKey(pageKey);
        WindowFactory.create(null, {
            "initialPageIdx": pageKey,
            "initialSubPage": subPage
        });
        root.close();
    }

    function openEntryUrl(entry: var): void {
        if (!entry || !entry.url)
            return;
        root.acknowledge([entry.revision]);
        Launch.openUrl(entry.url);
    }

    function openReleaseNotes(): void {
        if (root.releaseNotesUrl !== "")
            Launch.openUrl(root.releaseNotesUrl);
    }

    function setFilter(key: string): void {
        if (root.filterKey === key)
            return;
        root.filterKey = key;
        if (root.expandedId !== "") {
            const entry = root.entries.find(e => e.id === root.expandedId);
            if (!entry || (key !== "all" && root.categoryKey(entry) !== key))
                root.expandedId = "";
        }
        scrollAnim.stop();
        scroller.contentY = 0;
    }

    function focusChip(index: int): void {
        if (index < 0 || index >= filterRepeater.count)
            return;
        const chip = filterRepeater.itemAt(index);
        if (chip)
            chip.forceActiveFocus();
    }

    function focusInitial(): void {
        const selected = root.filterModels.findIndex(model => model.key === root.activeFilter);
        const chip = filterRepeater.itemAt(selected >= 0 ? selected : 0);
        if (chip)
            chip.forceActiveFocus();
        else
            container.forceActiveFocus();
    }

    function ensureVisible(item: var): void {
        if (!item || !scroller || !contentColumn)
            return;
        let parent = item;
        let inside = false;
        while (parent) {
            if (parent === scroller) {
                inside = true;
                break;
            }
            parent = parent.parent;
        }
        if (!inside)
            return;
        const pos = item.mapToItem(contentColumn, 0, 0);
        const top = pos.y;
        const bottom = pos.y + item.height;
        const margin = Tokens.spacing.large;
        const viewTop = scroller.contentY;
        const viewBottom = viewTop + scroller.height;
        let target = viewTop;
        if (top - margin < viewTop)
            target = Math.max(0, top - margin);
        else if (bottom + margin > viewBottom)
            target = Math.min(Math.max(0, scroller.contentHeight - scroller.height), bottom + margin - scroller.height);
        if (Math.abs(target - viewTop) < 0.5)
            return;
        if (Tokens.anim.enabled) {
            scrollAnim.stop();
            scrollAnim.to = target;
            scrollAnim.restart();
        } else {
            scroller.contentY = target;
        }
    }

    function saveState(): void {
        stateFile.setText(JSON.stringify({
            "schemaVersion": 1,
            "acknowledged": root.acknowledged,
            "showAfterUpdate": root.showAfterUpdate
        }));
    }

    function resolveState(): void {
        if (root.resolved || !root.stateResolved)
            return;
        root.resolved = true;

        root.loaded = true;
        if (root.shown)
            return;
        if (root.unreadCount > 0 && root.showAfterUpdate)
            root.reveal(true);
        else
            root.dismissed();
    }

    function reveal(animate: bool): void {
        const shouldAnimate = animate && Tokens.anim.enabled;
        if (!shouldAnimate) {
            root.animateReveal = false;
            root.headerEntered = true;
            root.heroEntered = true;
            root.listEntered = true;
            root.hasAnimated = true;
            root.shown = true;
            return;
        }
        root.animateReveal = false;
        root.headerEntered = false;
        root.heroEntered = false;
        root.listEntered = false;
        root.hasAnimated = false;
        root.shown = true;
        Qt.callLater(() => {
            root.animateReveal = true;
            entranceAnim.restart();
        });
    }

    function close(): void {
        if (!root.shown && !root.visible)
            return;
        root.acknowledgeAll();
        root.shown = false;
        root.dismissed();
    }

    function toggle(): void {
        if (root.visible)
            root.close();
        else
            root.reveal(false);
    }

    Config.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    Tokens.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    contentItem.Config.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")
    contentItem.Tokens.screen: screen ? screen.name : (Screens.screens[0]?.name ?? Quickshell.screens[0]?.name ?? "")

    // A window is visible unless it is told otherwise, so this has to be a binding: set from
    // the state file instead, the window maps for the moment it takes to read that file and
    // anyone with everything already read sees a flash of it at every start.
    visible: root.loaded && root.shown

    color: Colours.tPalette.m3surface
    surfaceFormat.opaque: false
    title: qsTr("What's New in Caelestia")

    implicitWidth: Math.max(600, Math.min(860, root.screenWidth - 96))
    implicitHeight: Math.max(480, Math.min(820, root.screenHeight - 128))
    minimumSize.width: 600
    minimumSize.height: 480

    onVisibleChanged: {
        if (root.visible)
            return;
        if (root.shown) {
            root.shown = false;
            root.acknowledgeAll();
            root.dismissed();
        }
    }

    onInitialStateChanged: {
        if (root.initialState && !root.stateResolved) {
            root.acknowledged = Array.isArray(root.initialState.acknowledged) ? root.initialState.acknowledged : [];
            root.showAfterUpdate = root.initialState.showAfterUpdate !== false;
            root.stateResolved = true;
            root.resolveState();
        }
    }

    BackgroundEffect.blurRegion: Region {
        Region { x: -10; y: -10; width: 1; height: 1 }
        Region { item: (GlobalConfig.appearance.transparency.enabled && GlobalConfig.appearance.blur) ? container : null }
    }

    Entries {
        id: entriesModel
    }

    FileView {
        id: stateFile

        printErrors: false
        path: `${Paths.state}/whatsnew.json`

        onLoaded: {
            try {
                const data = JSON.parse(text());
                root.acknowledged = Array.isArray(data.acknowledged) ? data.acknowledged : [];
                root.showAfterUpdate = data.showAfterUpdate !== false;
            } catch (e) {
                console.warn("WhatsNewWindow: ignoring unreadable state: " + e);
                root.acknowledged = [];
            }
            root.stateResolved = true;
            root.resolveState();
        }

        onLoadFailed: err => {
            if (err !== FileViewError.FileNotFound)
                console.warn("WhatsNewWindow: could not read state: " + err);
            root.stateResolved = true;
            root.resolveState();
        }
    }

    SequentialAnimation {
        id: entranceAnim

        ScriptAction {
            script: root.headerEntered = true
        }

        PauseAnimation {
            duration: 50
        }

        ScriptAction {
            script: root.heroEntered = true
        }

        PauseAnimation {
            duration: 80
        }

        ScriptAction {
            script: root.listEntered = true
        }

        PauseAnimation {
            duration: Tokens.anim.durations.expressiveDefaultSpatial + 40
        }

        ScriptAction {
            script: root.hasAnimated = true
        }
    }

    Anim {
        id: scrollAnim

        target: scroller
        property: "contentY"
        type: Anim.DefaultSpatial
    }

    Timer {
        id: expandRevealTimer

        property var target: null

        interval: Tokens.anim.durations.expressiveFastSpatial + 40
        onTriggered: {
            if (expandRevealTimer.target)
                root.ensureVisible(expandRevealTimer.target);
        }
    }

    Timer {
        id: initialFocusTimer

        interval: 80
        running: root.visible
        onTriggered: root.focusInitial()
    }

    Item {
        id: container

        readonly property Item focusedItem: Window.window ? Window.window.activeFocusItem : null

        anchors.fill: parent
        focus: true

        Keys.onEscapePressed: root.close()

        onFocusedItemChanged: {
            if (focusedItem)
                Qt.callLater(() => root.ensureVisible(focusedItem));
        }

        BlobGroup {
            id: blobGroup

            smoothing: root.blobSmoothing
            color: Colours.tPalette.m3surfaceContainerLow
        }

        BlobInvertedRect {
            anchors.fill: parent
            group: blobGroup
            opacity: Colours.tPalette.m3surfaceContainerLow.a
            radius: Tokens.rounding.largeIncreased
            borderLeft: Tokens.padding.medium
            borderRight: Tokens.padding.medium
            borderTop: Tokens.padding.medium
            borderBottom: Tokens.padding.medium
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: 0

            RowLayout {
                id: header

                Layout.fillWidth: true
                opacity: root.headerEntered ? 1 : 0
                spacing: Tokens.spacing.medium

                Behavior on opacity {
                    enabled: root.animateReveal && Tokens.anim.enabled

                    Anim {
                        type: Anim.FastEffects
                    }
                }

                Logo {
                    Layout.preferredWidth: 52
                    Layout.preferredHeight: 37
                    Layout.alignment: Qt.AlignVCenter
                    showBadge: false
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 1

                    StyledText {
                        text: qsTr("What's New")
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.title.builders.large.weight(Font.DemiBold).build()
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.subtitleText !== ""
                        text: root.subtitleText
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }
                }

                StyledRect {
                    id: unreadPill

                    readonly property bool hasUnread: root.unreadCount > 0

                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: unreadRow.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: 34
                    radius: Tokens.rounding.full
                    color: unreadPill.hasUnread ? Colours.palette.m3primaryContainer : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
                    antialiasing: true

                    Accessible.role: Accessible.StaticText
                    Accessible.name: unreadPill.hasUnread ? qsTr("%1 unread updates").arg(root.unreadCount) : qsTr("All updates read")

                    RowLayout {
                        id: unreadRow

                        anchors.centerIn: parent
                        spacing: Tokens.spacing.extraSmall

                        StyledRect {
                            visible: unreadPill.hasUnread
                            Layout.alignment: Qt.AlignVCenter
                            width: 7
                            height: 7
                            radius: Tokens.rounding.full
                            color: Colours.palette.m3primary
                        }

                        MaterialIcon {
                            visible: !unreadPill.hasUnread
                            text: "check_circle"
                            color: Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.size(Math.max(10, Math.round(Tokens.font.label.medium.pointSize * 1.15))).build()
                            fill: 1
                        }

                        StyledText {
                            text: unreadPill.hasUnread ? (root.unreadCount > 9 ? qsTr("9+ new") : qsTr("%1 new").arg(root.unreadCount)) : qsTr("All caught up")
                            color: unreadPill.hasUnread ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                        }
                    }
                }

                IconAction {
                    visible: root.releaseNotesUrl !== ""
                    description: qsTr("Release notes")
                    icon: "open_in_new"
                    onClicked: root.openReleaseNotes()
                }

                IconAction {
                    description: qsTr("Close")
                    icon: "close"
                    onClicked: root.close()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.topMargin: Tokens.spacing.medium
                color: Colours.palette.m3outlineVariant
                opacity: 0.55
            }

            Flow {
                id: filterFlow

                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.medium
                Layout.bottomMargin: Tokens.spacing.medium
                spacing: Tokens.spacing.small
                opacity: root.headerEntered ? 1 : 0

                Behavior on opacity {
                    enabled: root.animateReveal && Tokens.anim.enabled

                    Anim {
                        type: Anim.FastEffects
                    }
                }

                Repeater {
                    id: filterRepeater

                    model: root.filterModels

                    delegate: CategoryChip {
                        id: filterChip

                        required property var modelData
                        required property int index

                        label: modelData.label
                        icon: modelData.icon
                        count: modelData.count
                        selected: root.activeFilter === modelData.key
                        onActivated: root.setFilter(modelData.key)
                        onActiveFocusChanged: if (activeFocus) root.ensureVisible(filterChip)
                        onPreviousRequested: root.focusChip(index - 1)
                        onNextRequested: root.focusChip(index + 1)
                    }
                }
            }

            StyledFlickable {
                id: scroller

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: Tokens.spacing.extraSmall
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: contentColumn.implicitHeight + Tokens.spacing.large * 2
                ScrollBar.vertical: StyledScrollBar {
                    flickable: scroller
                    policy: ScrollBar.AsNeeded
                }

                ColumnLayout {
                    id: contentColumn

                    x: 0
                    y: Tokens.spacing.large
                    width: scroller.width - Tokens.padding.medium
                    spacing: Tokens.spacing.large

                    Repeater {
                        model: root.groups

                        delegate: ColumnLayout {
                            id: releaseGroup

                            required property var modelData
                            required property int index

                            visible: releaseGroup.index === 0 ? (root.heroVisible || releaseGroup.modelData.sections.length > 0) : releaseGroup.modelData.sections.length > 0
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.large

                            RowLayout {
                                visible: releaseGroup.index > 0
                                Layout.fillWidth: true
                                Layout.topMargin: releaseGroup.index > 0 ? Tokens.spacing.extraLarge : 0
                                spacing: Tokens.spacing.small

                                StyledText {
                                    text: qsTr("Version %1").arg(releaseGroup.modelData.version)
                                    color: Colours.palette.m3onSurface
                                    font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
                                }

                                StyledText {
                                    text: releaseGroup.modelData.date
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.medium
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                StyledText {
                                    text: qsTr("%1 changes").arg(releaseGroup.modelData.count)
                                    color: Colours.palette.m3onSurfaceVariant
                                    font: Tokens.font.label.medium
                                }
                            }

                            ReleaseHero {
                                visible: releaseGroup.index === 0 && root.heroVisible && root.heroEntry !== null
                                entry: root.heroEntry
                                info: root.categoryInfo(root.heroEntry ? root.categoryKey(root.heroEntry) : "update")
                                unread: root.heroEntry ? root.isUnread(root.heroEntry) : false
                                mediaSource: root.heroEntry ? entriesModel.mediaSource(root.heroEntry) : ""
                                mediaIsVideo: root.heroEntry ? root.isVideo(root.heroEntry.mediaUrl) : false
                                autoplay: Tokens.anim.enabled
                                revealed: root.heroEntered
                                entranceAnimate: root.animateReveal
                                onOpenSettings: root.openEntrySettings(root.heroEntry)
                                onOpenUrl: root.openEntryUrl(root.heroEntry)
                            }

                            Repeater {
                                model: releaseGroup.modelData.sections

                                delegate: ColumnLayout {
                                    id: sectionGroup

                                    required property var modelData
                                    required property int index

                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.small

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.topMargin: sectionGroup.index === 0 ? 0 : Tokens.spacing.small
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: sectionGroup.modelData.info.icon
                                            color: Colours.palette.m3onSurfaceVariant
                                            fontStyle: Tokens.font.icon.small
                                            fill: 1
                                        }

                                        StyledText {
                                            text: sectionGroup.modelData.info.label
                                            color: Colours.palette.m3onSurfaceVariant
                                            font: Tokens.font.label.builders.medium.weight(Font.DemiBold).capitalisation(Font.AllUppercase).letterSpacing(0.6).build()
                                        }

                                        StyledText {
                                            text: String(sectionGroup.modelData.entries.length)
                                            color: Colours.palette.m3onSurfaceVariant
                                            font: Tokens.font.label.medium
                                            opacity: 0.75
                                        }

                                        Rectangle {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 1
                                            color: Colours.palette.m3outlineVariant
                                            opacity: 0.5
                                        }
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: root.windowWide ? 2 : 1
                                        columnSpacing: Tokens.spacing.medium
                                        rowSpacing: Tokens.spacing.medium

                                        Repeater {
                                            model: sectionGroup.modelData.entries

                                            delegate: EntryCard {
                                                required property var modelData
                                                required property int index

                                                entry: modelData
                                                info: root.categoryInfo(root.categoryKey(modelData))
                                                unread: root.isUnread(modelData)
                                                mediaSource: entriesModel.mediaSource(modelData)
                                                mediaIsVideo: root.isVideo(modelData.mediaUrl)
                                                expanded: root.expandedId === modelData.id
                                                autoplay: Tokens.anim.enabled
                                                revealed: root.listEntered
                                                entranceAnimate: root.animateReveal
                                                revealIndex: index
                                                onPreviewToggled: card => root.togglePreview(modelData, card)
                                                onOpenSettings: root.openEntrySettings(modelData)
                                                onOpenUrl: root.openEntryUrl(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: !root.heroVisible && !root.groups.some(group => group.sections.length > 0)
                        Layout.fillWidth: true
                        Layout.topMargin: Tokens.spacing.extraExtraLarge
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: "task_alt"
                            color: Colours.palette.m3onSurfaceVariant
                            fontStyle: Tokens.font.icon.extraLarge
                            fill: 1
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: qsTr("No updates in this view")
                            color: Colours.palette.m3onSurfaceVariant
                            font: Tokens.font.body.medium
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Colours.palette.m3outlineVariant
                opacity: 0.55
            }

            RowLayout {
                id: footer

                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.medium
                Layout.bottomMargin: Tokens.spacing.extraSmall
                spacing: Tokens.spacing.medium
                opacity: root.listEntered ? 1 : 0

                Behavior on opacity {
                    enabled: root.animateReveal && Tokens.anim.enabled

                    Anim {
                        type: Anim.FastEffects
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.maximumWidth: 180
                    text: qsTr("Show after updates")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.medium
                    elide: Text.ElideRight
                }

                StyledSwitch {
                    id: showSwitch

                    Layout.alignment: Qt.AlignVCenter
                    text: qsTr("Show after updates")
                    checked: root.showAfterUpdate

                    onToggled: {
                        root.showAfterUpdate = showSwitch.checked;
                        root.saveState();
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                TextButton {
                    visible: root.unreadCount > 0
                    Layout.alignment: Qt.AlignVCenter
                    text: qsTr("Mark all as read")
                    type: TextButton.Text
                    font: Tokens.font.label.large
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.medium
                    onClicked: root.acknowledgeAll()
                }

                TextButton {
                    Layout.alignment: Qt.AlignVCenter
                    text: qsTr("Got it")
                    type: TextButton.Filled
                    font: Tokens.font.label.large
                    horizontalPadding: Tokens.padding.large
                    verticalPadding: Tokens.padding.medium
                    onClicked: root.close()
                }
            }
        }
    }

    component IconAction: IconButton {
        id: action

        property string description: ""

        Layout.alignment: Qt.AlignVCenter
        type: IconButton.Tonal
        padding: Tokens.padding.medium
        accessibleName: action.description

        Loader {
            asynchronous: true
            active: action.description !== ""
            width: 0
            height: 0

            sourceComponent: Component {
                Tooltip {
                    target: action
                    text: action.description
                }
            }
        }
    }
}
