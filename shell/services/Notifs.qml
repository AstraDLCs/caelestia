pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import qs.components.misc
import qs.services
import qs.utils
import "notifquery.js" as NotifQuery

Singleton {
    id: root

    property list<NotifData> list: []
    property int openCount: 0
    property int popupCount: 0

    readonly property int notifCap: Math.max(1, GlobalConfig.notifs.maxNotifs)

    property alias dnd: props.dnd
    /// Why another feature wants quiet: a game, a focus session, a stream. Reasons are
    /// named so they cannot clobber one another, and none of them touch `dnd`.
    property var dndHolders: ({})
    /// A manual "off" overrides active holds without dropping them, so a feature
    /// reasserting its reason does not turn quiet back on; releasing every hold clears it.
    property bool holdsSuppressed: false
    readonly property bool quiet: props.dnd || (Object.keys(root.dndHolders).length > 0 && !root.holdsSuppressed)
    property string lastSavedState: ""
    property string activeTargetOutput: ""
    property bool loaded

    function setDndHold(reason: string, held: bool): void {
        if (reason === "" || (reason in root.dndHolders) === held)
            return;

        const next = Object.assign({}, root.dndHolders);
        if (held)
            next[reason] = true;
        else
            delete next[reason];

        root.dndHolders = next;
        if (!held && Object.keys(next).length === 0)
            root.holdsSuppressed = false;
    }

    function announceQuietChange(enabled: bool): void {
        if (!GlobalConfig.utilities.toasts.dndChanged)
            return;

        if (enabled)
            Toaster.toast(qsTr("Do not disturb enabled"), qsTr("Popup notifications are now disabled"), "do_not_disturb_on");
        else
            Toaster.toast(qsTr("Do not disturb disabled"), qsTr("Popup notifications are now enabled"), "do_not_disturb_off");
    }

    function setQuiet(value: bool): void {
        const wasQuiet = root.quiet;
        const wasDnd = props.dnd;
        if (value) {
            root.holdsSuppressed = false;
            props.dnd = true;
        } else {
            root.holdsSuppressed = Object.keys(root.dndHolders).length > 0;
            props.dnd = false;
        }
        const nowQuiet = props.dnd || (Object.keys(root.dndHolders).length > 0 && !root.holdsSuppressed);
        if (nowQuiet !== wasQuiet && props.dnd === wasDnd)
            root.announceQuietChange(nowQuiet);
    }

    function toggleQuiet(): void {
        root.setQuiet(!root.quiet);
    }

    function getCursorOutputName(): string {
        const monitor = Kwin.monitors.find(m => m.name === Kwin.cursorOutputName()) || Kwin.focusedMonitor;
        return monitor?.name || Kwin.cursorOutputName() || "";
    }

    function getTargetOutput(): string {
        const cursorScreen = root.getCursorOutputName();
        if (GlobalConfig.notifs.monitor === "focused") {
            if (GlobalConfig.notifs.fullscreen === "off" && Kwin.hasFullscreenOn(cursorScreen)) {
                const scrList = Screens.screens || [];
                for (let i = 0; i < scrList.length; i++) {
                    const candidate = scrList[i].name;
                    if (candidate !== cursorScreen && !Kwin.hasFullscreenOn(candidate))
                        return candidate;
                }
                return "";
            }
            return cursorScreen;
        }
        return cursorScreen;
    }

    function hasFullscreen(): bool {
        return Kwin.hasFullscreen();
    }

    // Called only when an actual list of items is needed (serialisation, clear).
    function notClosed(): list<NotifData> { return list.filter(n => !n.closed) }

    function registerNotification(comp: NotifData): void {
        root.openCount++;
        if (comp.popup)
            root.popupCount++;

        const next = [comp, ...root.list];
        const cap = root.notifCap;
        if (next.length > cap) {
            const evicted = next.splice(cap);
            for (const old of evicted) old.close();
        }
        root.list = next;
    }

    /// Raises a notification the shell authored itself: there is no D-Bus
    /// notification behind it, and its actions run shell callbacks rather than
    /// the sender's. Kept out of the on-disk history, since those callbacks
    /// cannot survive a restart (see NotifData.shellRaised).
    function addShellNotification(params: var): NotifData {
        // The same bookkeeping the D-Bus path does: which screen a popup belongs to
        // is settled before it is created, because shouldShowPopup() reads it.
        root.activeTargetOutput = root.getTargetOutput();

        const comp = notifComp.createObject(root, {
            popup: root.shouldShowPopup(params.appName ?? ""),
            shellRaised: true,
            image: "",
            hints: ({}),
            appName: params.appName ?? qsTr("Caelestia"),
            summary: params.summary ?? "",
            body: params.body ?? "",
            appIcon: params.appIcon ?? "",
            materialIcon: params.materialIcon ?? "",
            actions: params.actions ?? [],
            resident: params.resident ?? true
        });

        root.registerNotification(comp);

        return comp;
    }

    function isMuted(appName: string): bool {
        return GlobalConfig.notifs.mutedApps.includes(appName);
    }

    function muteApp(appName: string): void {
        if (appName === "")
            return;

        if (!root.isMuted(appName)) {
            GlobalConfig.notifs.mutedApps = Array.from(GlobalConfig.notifs.mutedApps).concat([appName]);
            GlobalConfig.save();
        }

        const dropped = root.list.filter(n => n.appName === appName);
        if (dropped.length === 0)
            return;

        root.list = root.list.filter(n => n.appName !== appName);
        for (const notif of dropped)
            notif.close();
    }

    function unmuteApp(appName: string): void {
        if (!root.isMuted(appName))
            return;

        GlobalConfig.notifs.mutedApps = Array.from(GlobalConfig.notifs.mutedApps).filter(name => name !== appName);
        GlobalConfig.save();
    }

    function matchesQuery(notif: NotifData, query: string): bool {
        return NotifQuery.matches(notif.appName, notif.summaryPlain, notif.bodyPlain, query);
    }

    function isSilenced(appName: string): bool {
        if (root.isMuted(appName))
            return true;

        if (root.quiet && !Focus.allows(appName))
            return true;
        if (GlobalConfig.notifs.fullscreen !== "off")
            return false;

        if (GlobalConfig.notifs.monitor === "focused") {
            const targetName = root.activeTargetOutput || root.getTargetOutput();
            return targetName === "" || Kwin.hasFullscreenOn(targetName);
        }

        const scrList = Screens.screens || [];
        if (scrList.length > 0)
            return scrList.every(s => Kwin.hasFullscreenOn(s.name));

        return hasFullscreen();
    }

    function shouldShowPopup(appName: string): bool {
        if ([...Visibilities.screens.values()].some(v => v.sidebar))
            return false;

        return !root.isSilenced(appName);
    }

    function shouldPlaySound(notif: Notification): bool {
        if (notif.appName === "caelestia-cli" || GlobalConfig.audio.sounds.disabledNotifApps.includes(notif.appName))
            return false;

        return !root.isSilenced(notif.appName);
    }

    function clear(): void {
        const toClose = root.list;
        root.list = [];
        root.openCount = 0;
        root.popupCount = 0;
        for (let i = 0; i < toClose.length; i++)
            toClose[i].close();
        saveTimer.stop();
        root.lastSavedState = "[]";
        storage.setText("[]");
    }

    function toPlainList(): var {
        return root.notClosed().filter(n => !n.shellRaised).map(n => ({
                        time: n.time,
                        id: n.id,
                        summary: n.summary,
                        body: n.body,
                        appIcon: n.appIcon,
                        appName: n.appName,
                        image: n.image,
                        desktopEntry: n.desktopEntry,
                        expireTimeout: n.expireTimeout,
                        urgency: n.urgency,
                        resident: n.resident,
                        hasActionIcons: n.hasActionIcons,
                        actions: n.actions
                    }));
    }

    function persistedJson(): string {
        return JSON.stringify(root.toPlainList());
    }

    onDndChanged: {
        const effectiveQuiet = root.dnd || (Object.keys(root.dndHolders).length > 0 && !root.holdsSuppressed);
        if (effectiveQuiet === root.dnd)
            root.announceQuietChange(root.dnd);
    }

    onListChanged: {
        if (loaded)
            saveTimer.restart();
    }

    Timer {
        id: saveTimer

        interval: Math.min(10000, 3000 + root.list.length * 10)
        onTriggered: {
            const serialized = root.persistedJson();
            if (serialized === root.lastSavedState)
                return;
            root.lastSavedState = serialized;
            storage.setText(serialized);
        }
    }

    PersistentProperties {
        id: props

        property bool dnd

        reloadableId: "notifs"
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true
        // Lets clients offer reply-from-the-notification. The shell answers it in
        // the sidebar dock; a passive toast cannot take keyboard focus.
        inlineReplySupported: true

        onNotification: notif => {
            notif.tracked = true;

            // No NotifData is built for it, because filing is what counts a
            // notification and this one is never filed.
            if (root.isMuted(notif.appName)) {
                notif.dismiss();
                return;
            }

            root.activeTargetOutput = root.getTargetOutput();

            const showPopup = root.shouldShowPopup(notif.appName);
            const comp = notifComp.createObject(root, {
                popup: showPopup,
                notification: notif
            });

            root.registerNotification(comp);

            if (root.shouldPlaySound(notif))
                Audio.playNotification();
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        onLoaded: {
            let data;
            try {
                data = JSON.parse(text());
            } catch (err) {
                Logger.log("[Notifs] saved notifications are corrupt, starting fresh:", err);
                data = [];
            }
            if (!Array.isArray(data)) {
                Logger.log("[Notifs] saved notifications are not a list, starting fresh");
                data = [];
            }
            data.sort((a, b) => b.time - a.time);
            const cap = root.notifCap;
            root.list = data.slice(0, cap).map(n => notifComp.createObject(root, n));

            root.openCount = root.list.filter(n => !n.closed).length;
            root.popupCount = root.list.filter(n => n.popup).length;
            root.lastSavedState = root.persistedJson();
            root.loaded = true;
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                root.lastSavedState = "[]";
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    Process {
        id: secureStorage

        running: root.loaded
        command: ["sh", "-c", "f=$1; [ -e \"$f\" ] || install -m 600 /dev/null \"$f\"; chmod 600 \"$f\" 2>/dev/null; true", "_", `${Paths.state}/notifs.json`]
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: qsTr("Clear all notifications")
        onPressed: root.clear()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: qsTr("Toggle do not disturb")
        onPressed: root.toggleQuiet()
    }

    IpcHandler {
        /// Live snapshot of the list plus the quiet state, for out-of-process views
        /// (the lock screen) that cannot read the in-process model. Same `toPlainList()`
        /// the persisted history uses, so both views describe the same notifications.
        function list(): string {
            return JSON.stringify({
                quiet: root.quiet,
                items: root.toPlainList()
            });
        }

        function clear(): void {
            root.clear();
        }

        function mutedApps(): string {
            return JSON.stringify(GlobalConfig.notifs.mutedApps);
        }

        function mute(appName: string): void {
            root.muteApp(appName);
        }

        function unmute(appName: string): void {
            root.unmuteApp(appName);
        }

        function search(query: string): string {
            return JSON.stringify(root.list.filter(n => root.matchesQuery(n, query)).map(n => n.appName));
        }

        function isDndEnabled(): bool {
            return root.quiet;
        }

        /// Claim or release a named reason to stay quiet. The lock screen's game is
        /// the caller that cannot touch the model directly.
        function setDndHold(reason: string, held: bool): void {
            root.setDndHold(reason, held);
        }

        function toggleDnd(): void {
            root.toggleQuiet();
        }

        function enableDnd(): void {
            root.setQuiet(true);
        }

        function disableDnd(): void {
            root.setQuiet(false);
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {
            onClosedChanged: {
                root.openCount = closed ? Math.max(0, root.openCount - 1) : root.openCount + 1;
            }
            onPopupChanged: {
                root.popupCount = popup ? root.popupCount + 1 : Math.max(0, root.popupCount - 1);
                if (root.popupCount === 0)
                    root.activeTargetOutput = "";
            }
        }
    }
}
