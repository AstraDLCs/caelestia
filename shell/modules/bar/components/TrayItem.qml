pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services
import qs.utils

// A tray icon is a bar icon whose glyph an app draws: the same slot, the same hover
// name, the same drag. Only the buttons differ, because the app owns what they do.
BarIcon {
    id: root

    required property SystemTrayItem modelData

    readonly property string key: TrayRegistry.keyOfItem(root.modelData)
    readonly property string popoutName: TrayRegistry.popoutNameOf(root.modelData)
    readonly property bool hasMenuEntries: menuOpener.children.values.some(entry => !entry.isSeparator)
    readonly property int iconSize: Math.round(Tokens.font.icon.small.pointSize * 1.33 * root.iconScale)

    function trayPid(item: var): string {
        const id = String(item?.id ?? "");
        const match = /(?:^|-)(\d+)-\d+$/.exec(id);
        return match ? match[1] : "";
    }

    function appCandidates(item: var): var {
        const names = [];
        const push = value => {
            const text = String(value ?? "").trim();
            if (text.length < 2 || /^org\.kde\.StatusNotifierItem/i.test(text) || /^\d+-\d+$/.test(text))
                return;
            for (const variant of [text, text.replace(/\s+/g, "-"), text.replace(/\s+/g, "")]) {
                const lowered = variant.toLowerCase();
                if (lowered.length >= 2 && !names.includes(lowered))
                    names.push(lowered);
            }
        };

        push(TrayRegistry.displayName(item));
        push(item?.title);
        push(item?.tooltipTitle);
        for (const key of TrayRegistry.keysOf(item)) {
            if (key.startsWith("proc:") || key.startsWith("icon:"))
                push(key.slice(key.indexOf(":") + 1));
            else if (!key.startsWith("tray:") && !key.includes("_status_icon"))
                push(key);
        }
        return names;
    }

    function appWindows(item: var): var {
        const wins = Kwin.windowList || [];
        if (wins.length === 0)
            return [];

        const pid = root.trayPid(item);
        if (pid.length > 0) {
            const byPid = wins.filter(w => String(w?.pid ?? "") === pid);
            if (byPid.length > 0)
                return byPid;
        }

        const names = root.appCandidates(item);
        if (names.length === 0)
            return [];

        return wins.filter(w => {
            if (!w)
                return false;
            if (Kwin.classNamesApp(w.class ?? "", names))
                return true;
            const title = String(w.title ?? "").toLowerCase();
            return names.some(name => name.length >= 4 && title.includes(name));
        });
    }

    function appEntry(item: var): var {
        const names = root.appCandidates(item);
        for (const name of names) {
            const entry = DesktopEntries.heuristicLookup(name);
            if (entry)
                return entry;
        }
        for (const entry of DesktopEntries.applications?.values ?? []) {
            if (Kwin.classNamesApp(entry.id, names))
                return entry;
        }
        return null;
    }

    function openApp(item: var): void {
        if (!item)
            return;

        const wins = root.appWindows(item);
        if (wins.length > 0) {
            const activeAddr = Kwin.activeWindow && Kwin.activeWindow.address ? String(Kwin.activeWindow.address) : "";
            const target = wins.find(w => !w.minimized && (w.focused || String(w.address) === activeAddr)) ?? wins.find(w => !w.minimized) ?? wins[0];
            const address = target?.address ? String(target.address) : "";
            if (address.length > 0) {
                Kwin.raiseWindow(address);
                Kwin.focusWindow(address);
                return;
            }
        }

        const entry = root.appEntry(item);
        if (entry) {
            Launch.launchEntry(entry);
            return;
        }
        item.activate();
    }

    entryId: TrayRegistry.rowOf(root.key)
    draggable: true
    dragKind: "icon"
    dragKey: root.key
    tooltip: root.modelData ? TrayRegistry.displayName(root.modelData) : ""
    accessibleName: root.tooltip
    accessibleDescription: root.hasMenuEntries && root.popouts ? qsTr("Left-click activates, right-click opens the menu, middle-click runs the secondary action.") : qsTr("Left-click activates, middle- or right-click runs the secondary action.")

    onActivated: root.openApp(root.modelData)

    onMiddleActivated: {
        if (root.modelData)
            root.modelData.secondaryActivate();
    }

    onContextMenuRequested: {
        if (root.hasMenuEntries && root.popouts) {
            root.openPopout(root.popoutName);
            if (root.popouts.hasCurrent && root.popouts.currentName === root.popoutName)
                root.popouts.staysOpen = true;
        } else if (root.modelData) {
            root.modelData.secondaryActivate();
        }
    }

    glyphComponent: Component {
        StyledClippingRect {
            implicitWidth: root.iconSize
            implicitHeight: root.iconSize
            radius: Tokens.rounding.extraSmall * root.iconScale

            ColouredIcon {
                anchors.fill: parent
                implicitSize: root.iconSize
                source: Icons.getTrayIcon(root.key, root.modelData?.icon ?? "")
                colour: Colours.palette.m3secondary
                layer.enabled: Config.bar.tray.recolour
            }
        }
    }

    QsMenuOpener {
        id: menuOpener

        menu: root.modelData?.menu ?? null // qmllint disable unresolved-type
    }
}
