pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import qs.services
import qs.utils
import "notifquery.js" as NotifQuery

QtObject {
    id: notif

    property bool popup
    property bool closed
    property var locks: new Set()

    property date time: new Date()
    property string timeStr: qsTr("now")
    readonly property bool fresh: timeStr === qsTr("now")

    readonly property Timer timeStrTimer: Timer {
        running: !notif.closed
        repeat: true
        interval: 5000
        onTriggered: notif.updateTimeStr()
    }

    property Notification notification
    property string id
    property string summary
    property string body
    property string appIcon
    property string materialIcon
    property string appName
    property string image
    property string desktopEntry
    // Chromium-based browsers lead a site's notification body with its origin
    // (`<a href="https://web.whatsapp.com/">web.whatsapp.com</a>` and a blank line),
    // which pushes the message itself down. Drop that line for display only.
    readonly property string displayBody: NotifQuery.isChromiumSender(appName, hints?.["desktop-entry"]) ? NotifQuery.stripOrigin(body) : body
    // Body with markup stripped, for single-line previews (eliding raw markup cuts tags in half)
    readonly property string bodyPlain: notif.cleanPreview(displayBody)
    readonly property string bodyStyled: notif.cleanBody(displayBody)
    readonly property string summaryPlain: summary.replace(/<\/?([a-zA-Z][a-zA-Z0-9]*)\b[^>]*\/?>/gi, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim()
    property var hints
    property real expireTimeout: GlobalConfig.notifs.defaultExpireTimeout
    property int urgency: NotificationUrgency.Normal
    property bool resident
    property bool hasActionIcons
    property bool shellRaised
    property list<var> actions

    readonly property bool hasInlineReply: notif.notification?.hasInlineReply ?? false
    readonly property string inlineReplyPlaceholder: notif.notification?.inlineReplyPlaceholder || qsTr("Reply…")

    readonly property bool hasFullscreen: Kwin.hasFullscreen()

    readonly property Timer timer: Timer {
        running: true
        interval: notif.expireTimeout > 0 ? notif.expireTimeout : notif.hasFullscreen ? GlobalConfig.notifs.fullscreenExpireTimeout : GlobalConfig.notifs.defaultExpireTimeout
        onTriggered: {
            if (GlobalConfig.notifs.expire || notif.hasFullscreen)
                notif.popup = false;
        }
    }

    readonly property LazyLoader dummyImageLoader: LazyLoader {
        active: false

        // qmllint disable uncreatable-type
        PanelWindow {
            // qmllint enable uncreatable-type
            implicitWidth: TokenConfig.sizes.notifs.image
            implicitHeight: TokenConfig.sizes.notifs.image
            color: "transparent"
            mask: Region {}

            Image {
                function tryCache(): void {
                    if (status !== Image.Ready || width != TokenConfig.sizes.notifs.image || height != TokenConfig.sizes.notifs.image)
                        return;

                    const cacheKey = notif.appName + notif.summary + notif.id + notif.image;
                    let h1 = 0xdeadbeef, h2 = 0x41c6ce57, ch;
                    for (let i = 0; i < cacheKey.length; i++) {
                        ch = cacheKey.charCodeAt(i);
                        h1 = Math.imul(h1 ^ ch, 2654435761);
                        h2 = Math.imul(h2 ^ ch, 1597334677);
                    }
                    h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507);
                    h1 ^= Math.imul(h2 ^ (h2 >>> 13), 3266489909);
                    h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507);
                    h2 ^= Math.imul(h1 ^ (h1 >>> 13), 3266489909);
                    const hash = (h2 >>> 0).toString(16).padStart(8, 0) + (h1 >>> 0).toString(16).padStart(8, 0);

                    const cache = `${Paths.notifimagecache}/${hash}.png`;
                    CUtils.saveItem(this, Qt.resolvedUrl(cache), () => {
                        notif.image = cache;
                        notif.dummyImageLoader.active = false;
                    });
                }

                anchors.fill: parent
                source: Qt.resolvedUrl(notif.image)
                fillMode: Image.PreserveAspectCrop
                cache: false
                asynchronous: true
                opacity: 0

                onStatusChanged: tryCache()
                onWidthChanged: tryCache()
                onHeightChanged: tryCache()
            }
        }
    }

    readonly property Connections conn: Connections {
        function onClosed(): void {
            if (!notif.closed)
                notif.close();
        }

        function onSummaryChanged(): void {
            notif.summary = notif.notification.summary;
        }

        function onBodyChanged(): void {
            notif.body = notif.notification.body;
        }

        function onAppIconChanged(): void {
            notif.appIcon = notif.notification.appIcon;
        }

        function onAppNameChanged(): void {
            notif.appName = notif.notification.appName;
        }

        function onDesktopEntryChanged(): void {
            notif.desktopEntry = notif.notification.desktopEntry ?? "";
        }

        function onImageChanged(): void {
            notif.image = notif.notification.image;
            notif.maybeTriggerDummyImageLoader();
        }

        function onExpireTimeoutChanged(): void {
            notif.expireTimeout = notif.notification.expireTimeout;
        }

        function onUrgencyChanged(): void {
            notif.urgency = notif.notification.urgency;
        }

        function onResidentChanged(): void {
            notif.resident = notif.notification.resident;
        }

        function onHasActionIconsChanged(): void {
            notif.hasActionIcons = notif.notification.hasActionIcons;
        }

        function onActionsChanged(): void {
            // qmllint disable unresolved-type
            notif.actions = notif.notification.actions.map(a => ({
                        // qmllint enable unresolved-type
                        identifier: a.identifier,
                        text: a.text,
                        invoke: () => a.invoke()
                    }));
        }

        function onHintsChanged(): void {
            notif.hints = notif.notification.hints;
        }

        target: notif.notification
    }

    function cleanPreview(raw: string): string {
        if (!raw)
            return "";

        return raw.replace(/(?:<|&lt;)\s*\/?\s*br\s*\/?\s*(?:>|&gt;)\s*\n?|\r?\n/gi, " ")
            .replace(/<\/?([a-zA-Z][a-zA-Z0-9]*)\b[^>]*\/?>/gi, " ")
            .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
            .replace(/[*`~]/g, "")
            .replace(/&quot;/g, '"')
            .replace(/&apos;|&#39;/g, "'")
            .replace(/&lt;/g, "<")
            .replace(/&gt;/g, ">")
            .replace(/&amp;/g, "&")
            .replace(/\s+/g, " ")
            .trim();
    }

    function cleanBody(raw: string): string {
        if (!raw)
            return "";

        return raw.replace(/(?:<|&lt;)\s*\/?\s*br\s*\/?\s*(?:>|&gt;)\s*\n?|\r?\n/gi, "<br>")
            .replace(/<\/?(?:div|span|p)\b[^>]*>/gi, "")
            .replace(/\*\*([^*]+)\*\*/g, "<b>$1</b>")
            .replace(/(^|[\s(])\*([^*\n]+)\*(?=[\s).,!?]|$)/g, "$1<b>$2</b>")
            .replace(/`([^`]+)`/g, "<code>$1</code>")
            .replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2">$1</a>')
            .replace(/(^|[\s(])(https?:\/\/[^\s<)]+?)([.,;:!?]?)(?=[\s)]|$)/g, '$1<a href="$2">$2</a>$3')
            .replace(/<(?!\/?(?:b|i|u|s|a|code|br)\b)/gi, "&lt;")
            .replace(/&quot;/g, '"')
            .replace(/&apos;|&#39;/g, "'")
            .replace(/(?:<br\s*\/?>\s*){3,}/gi, "<br><br>")
            .replace(/^(?:\s*<br\s*\/?>\s*)+|(?:\s*<br\s*\/?>\s*)+$/gi, "")
            .trim();
    }

    function updateTimeStr(): void {
        const diff = Date.now() - time.getTime();
        const m = Math.floor(diff / 60000);

        if (m < 1) {
            timeStr = qsTr("now");
            timeStrTimer.interval = 5000;
        } else {
            const h = Math.floor(m / 60);
            const d = Math.floor(h / 24);

            if (d > 0) {
                timeStr = `${d}d`;
                timeStrTimer.interval = 3600000;
            } else if (h > 0) {
                timeStr = `${h}h`;
                timeStrTimer.interval = 300000;
            } else {
                timeStr = `${m}m`;
                timeStrTimer.interval = m < 10 ? 30000 : 60000;
            }
        }
    }

    function maybeTriggerDummyImageLoader(): void {
        if (image.startsWith("image://icon//"))
            image = "file://" + image.slice("image://icon/".length);
        if (image && !image.startsWith("image://icon/") && !image.startsWith(Paths.notifimagecache))
            dummyImageLoader.active = true;
    }

    /// Returns false if there was nothing to do.
    function activate(): bool {
        const action = actions.find(a => a.identifier === "default")
            ?? actions.find(a => a.identifier === "open")
            ?? actions.find(a => a.identifier === "run")
            ?? (actions.length === 1 ? actions[0] : null);
        if (action)
            action.invoke();

        // Some senders (Telegram Desktop among them) answer the default action but
        // never raise their window, and a tray-only instance has no window to ask.
        // Closing the loop here is what makes the click actually show the app.
        const appActivated = notif.activateApp();
        return !!action || appActivated;
    }

    function appCandidates(): var {
        const names = [];
        const push = value => {
            const text = String(value ?? "").trim();
            if (text.length < 2 || text.includes("/") || text.startsWith("file:"))
                return;

            for (const variant of [text, text.replace(/\s+/g, "-"), text.replace(/\s+/g, "."), text.replace(/\s+/g, "")]) {
                const lowered = variant.toLowerCase();
                if (lowered.length >= 2 && !names.includes(lowered))
                    names.push(lowered);
            }
        };

        push(notif.desktopEntry);
        push(notif.hints?.["desktop-entry"]);
        push(notif.appIcon);
        push(notif.appName);
        return names;
    }

    function appEntry(): var {
        const names = notif.appCandidates();
        for (let i = 0; i < names.length; i++) {
            const entry = DesktopEntries.heuristicLookup(names[i]);
            if (entry)
                return entry;
        }

        // A notification names the app ("Telegram Desktop") while the window class
        // is the desktop id ("org.telegram.desktop"). Compare both spellings, the
        // same way the dock and the tray decide what belongs to one another.
        const apps = DesktopEntries.applications?.values ?? [];
        for (let i = 0; i < apps.length; i++) {
            const entry = apps[i];
            if (!entry)
                continue;
            if ([entry.id, entry.startupClass ?? ""].some(id => names.some(name => Kwin.classNamesApp(id, [name]))))
                return entry;
        }
        return null;
    }

    function appWindows(entry: var): var {
        const wins = Kwin.windowList || [];
        if (wins.length === 0)
            return [];

        const names = notif.appCandidates();
        if (entry) {
            names.push(entry.id, entry.startupClass ?? "", entry.name ?? "");
        }
        if (names.length === 0)
            return [];

        return wins.filter(w => w && Kwin.classNamesApp(w.class ?? "", names));
    }

    function activateApp(): bool {
        if (shellRaised)
            return false;

        const lowerApp = (appName ?? "").toLowerCase();
        if (lowerApp === "notify-send"
                || lowerApp.startsWith("caelestia")
                || lowerApp === "screenshot"
                || lowerApp === "color picker")
            return false;

        const desktopHint = desktopEntry || hints?.["desktop-entry"];
        if (desktopHint && desktopHint.toLowerCase().startsWith("caelestia"))
            return false;

        const entry = notif.appEntry();
        if (!entry || entry.id.includes("caelestia-shell"))
            return false;

        const wins = notif.appWindows(entry);
        if (wins.length > 0) {
            const activeAddr = Kwin.activeWindow && Kwin.activeWindow.address ? String(Kwin.activeWindow.address) : "";
            const target = wins.find(w => !w.minimized && (w.focused || String(w.address) === activeAddr))
                ?? wins.find(w => !w.minimized)
                ?? wins[0];
            const address = target?.address ? String(target.address) : "";
            if (address.length > 0) {
                Kwin.raiseWindow(address);
                Kwin.focusWindow(address);
                return true;
            }
        }

        Launch.launchEntry(entry);
        return true;
    }

    function invokeAction(action: var): void {
        if (!action)
            return;

        action.invoke();
        // The primary action means "open this", so the same window handling as a
        // card click applies. Other actions (mark as read, reply, ...) only act.
        if (action.identifier === "default" || action.identifier === "open" || action.identifier === "run")
            notif.activateApp();
    }

    function sendReply(text: string): void {
        const trimmed = (text ?? "").trim();
        if (!notification || !hasInlineReply || !trimmed)
            return;
        notification.sendInlineReply(trimmed);
    }

    function lock(item: Item): void {
        locks.add(item);
    }

    function unlock(item: Item): void {
        locks.delete(item);
        if (closed)
            close();
    }

    function close(): void {
        if (closed && !notification)
            return;
        closed = true;
        if (locks.size > 0)
            return;

        if (Notifs.list.includes(this))
            Notifs.list = Notifs.list.filter(n => n !== this);
        const notifObj = notification;
        notification = null;
        notifObj?.dismiss();
        destroy();
    }

    Component.onCompleted: {
        if (!notification)
            return;

        id = notification.id;
        summary = notification.summary;
        body = notification.body;
        appIcon = notification.appIcon;
        appName = notification.appName;
        image = notification.image;
        desktopEntry = notification.desktopEntry ?? "";
        maybeTriggerDummyImageLoader();
        expireTimeout = notification.expireTimeout;
        hints = notification.hints;
        urgency = notification.urgency;
        resident = notification.resident;
        hasActionIcons = notification.hasActionIcons;
        // qmllint disable unresolved-type
        actions = notification.actions.map(a => ({
                    // qmllint enable unresolved-type
                    identifier: a.identifier,
                    text: a.text,
                    invoke: () => a.invoke()
                }));
    }
}
