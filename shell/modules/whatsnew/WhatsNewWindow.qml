pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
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

    readonly property bool windowWide: root.width >= 760
    readonly property var currentScreen: root.screen ? root.screen : (Screens.screens[0] ?? Quickshell.screens[0] ?? null)
    readonly property real screenWidth: root.currentScreen && root.currentScreen.width ? root.currentScreen.width : 860
    readonly property real screenHeight: root.currentScreen && root.currentScreen.height ? root.currentScreen.height : 700
    readonly property real blobSmoothing: Tokens.rounding.medium

    property string filterKey: "all"
    property var acknowledged: []
    property bool showAfterUpdate: true
    property bool stateResolved: false
    property bool resolved: false
    property bool loaded: false
    property bool shown: false
    property bool headerEntered: true
    property bool heroEntered: true
    property bool listEntered: true
    property bool animateReveal: false
    property string expandedId: ""
    property var initialState: null

    signal dismissed()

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
        root.acknowledge(whatsnewModel.entries.map(entry => entry.revision));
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
        if (whatsnewModel.releaseNotesUrl !== "")
            Launch.openUrl(whatsnewModel.releaseNotesUrl);
    }

    function setFilter(key: string): void {
        if (root.filterKey === key)
            return;
        root.filterKey = key;
        if (root.expandedId !== "") {
            const entry = whatsnewModel.entries.find(e => e.id === root.expandedId);
            if (!entry || (key !== "all" && whatsnewModel.categoryKey(entry) !== key))
                root.expandedId = "";
        }
        scrollAnim.stop();
        scroller.contentY = 0;
    }

    function focusInitial(): void {
        if (!filterBar.focusSelected())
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
        if (whatsnewModel.unreadCount > 0 && root.showAfterUpdate)
            root.reveal(true);
        else
            Qt.callLater(() => {
                if (!root.shown)
                    root.dismissed();
            });
    }

    function reveal(animate: bool): void {
        const shouldAnimate = animate && Tokens.anim.enabled;
        if (!shouldAnimate) {
            root.animateReveal = false;
            root.headerEntered = true;
            root.heroEntered = true;
            root.listEntered = true;
            root.shown = true;
            return;
        }
        root.animateReveal = false;
        root.headerEntered = false;
        root.heroEntered = false;
        root.listEntered = false;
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

    WhatsNewModel {
        id: whatsnewModel

        entries: entriesModel.list
        acknowledged: root.acknowledged
        filterKey: root.filterKey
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

            WhatsNewHeader {
                subtitle: whatsnewModel.subtitleText
                unreadCount: whatsnewModel.unreadCount
                showReleaseNotes: whatsnewModel.releaseNotesUrl !== ""
                revealed: root.headerEntered
                entranceAnimate: root.animateReveal
                onReleaseNotesRequested: root.openReleaseNotes()
                onCloseRequested: root.close()
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                Layout.topMargin: Tokens.spacing.medium
                color: Colours.palette.m3outlineVariant
                opacity: 0.55
            }

            WhatsNewFilterBar {
                id: filterBar

                models: whatsnewModel.filterModels
                activeFilter: whatsnewModel.activeFilter
                revealed: root.headerEntered
                entranceAnimate: root.animateReveal
                onFilterSelected: key => root.setFilter(key)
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
                        model: whatsnewModel.groups

                        delegate: ReleaseGroup {
                            required property var modelData
                            required property int index

                            group: modelData
                            hero: whatsnewModel.hero
                            showHero: index === 0 && whatsnewModel.heroVisible
                            latest: index === 0
                            acknowledged: root.acknowledged
                            expandedId: root.expandedId
                            heroRevealed: root.heroEntered
                            listRevealed: root.listEntered
                            entranceAnimate: root.animateReveal
                            wide: root.windowWide
                            autoplay: Tokens.anim.enabled
                            onPreviewToggled: (entry, card) => root.togglePreview(entry, card)
                            onOpenSettings: entry => root.openEntrySettings(entry)
                            onOpenUrl: entry => root.openEntryUrl(entry)
                        }
                    }

                    ColumnLayout {
                        visible: !whatsnewModel.hasVisibleContent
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

            WhatsNewFooter {
                unreadCount: whatsnewModel.unreadCount
                showAfterUpdate: root.showAfterUpdate
                revealed: root.listEntered
                entranceAnimate: root.animateReveal
                onShowAfterUpdateToggled: show => {
                    root.showAfterUpdate = show;
                    root.saveState();
                }
                onMarkAllReadRequested: root.acknowledgeAll()
                onCloseRequested: root.close()
            }
        }
    }
}
