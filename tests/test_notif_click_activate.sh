#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTIF_DATA="$REPO_ROOT/shell/services/NotifData.qml"
NOTIF_POPUP="$REPO_ROOT/shell/modules/notifications/Notification.qml"
SWIPE_DELEGATE="$REPO_ROOT/shell/modules/sidebar/NotifSwipeDelegate.qml"
NOTIF_ACTION_LIST="$REPO_ROOT/shell/modules/sidebar/NotifActionList.qml"
NOTIFS_SCHEMA="$REPO_ROOT/shell/plugin/src/Caelestia/Config/notifsconfig.hpp"

test_click_activation_is_on_by_default() {
    local schema
    schema="$(cat "$NOTIFS_SCHEMA")"

    assert_contains "$schema" 'CONFIG_GLOBAL_PROPERTY(bool, actionOnClick, true)' \
        "clicking a notification must activate it by default"
}

test_notif_data_defines_activate_failsafes() {
    local content
    content="$(cat "$NOTIF_DATA")"

    assert_contains "$content" 'function activate(): bool' \
        "NotifData must define activate typed function"
    assert_contains "$content" 'if (shellRaised)' \
        "activate must guard against shellRaised notifications launching apps"
    assert_contains "$content" 'lowerApp === "notify-send"' \
        "activate must guard against CLI notify-send"
    assert_contains "$content" 'lowerApp.startsWith("caelestia")' \
        "activate must guard against internal caelestia tools"
    assert_contains "$content" 'entry.id.includes("caelestia-shell")' \
        "activate must never launch caelestia-shell desktop entry"
    assert_contains "$content" 'actions.find(a => a.identifier === "open")' \
        "activate should support open action as primary fallback"
    assert_contains "$content" 'const appActivated = notif.activateApp();' \
        "activate must still reach the sending app after invoking an action"
    assert_contains "$content" 'return !!action || appActivated;' \
        "an invoked action must count as handled even when no window was found"
    assert_contains "$content" 'function activateApp(): bool' \
        "app activation must be shared by the action and fallback paths"
    assert_contains "$content" 'Kwin.focusWindow(address);' \
        "an existing app window must be raised before launching another instance"
    assert_contains "$content" 'function invokeAction(action: var): void' \
        "primary action buttons must share the window handling with card clicks"
}

test_primary_action_buttons_focus_the_app() {
    assert_contains "$(cat "$NOTIF_POPUP")" 'root.modelData?.invokeAction(modelData)' \
        "the popup action button must go through invokeAction"
    assert_contains "$(cat "$NOTIF_ACTION_LIST")" 'root.notif.invokeAction(action.modelData)' \
        "the sidebar action button must go through invokeAction"
}

test_popup_guards_link_clicks_and_swipes() {
    local popup
    popup="$(cat "$NOTIF_POPUP")"

    assert_contains "$popup" 'swiped || (root.expanded && body.hoveredLink)' \
        "popup click handler must guard against hoveredLink and swipe gestures"
    assert_contains "$popup" 'swiped = Math.abs(root.x) > drag.threshold;' \
        "popup onReleased must update swiped state"
    assert_contains "$popup" 'swiped = false;' \
        "popup onPressed must reset swiped state"
}

test_swipe_delegate_resets_swiped_on_pressed() {
    local delegate
    delegate="$(cat "$SWIPE_DELEGATE")"

    assert_contains "$delegate" 'root.swiped = false;' \
        "swipe delegate onPressed must reset swiped state"
}

test_activate_runtime_logic() {
    if ! command -v qml6 >/dev/null 2>&1; then
        skip_test "qml6 not available for runtime execution test"
        return 0
    fi

    local tmp_qml output
    tmp_qml="$(mktemp /tmp/test_activate_XXXXXX.qml)"

    cat <<'EOF' > "$tmp_qml"
import QtQml

QtObject {
    id: root

    property var lastLaunched: null
    property var lastFocused: null
    property var windows: []
    property var mockLaunch: QtObject {
        function launchEntry(entry: var): void {
            root.lastLaunched = entry.id;
        }
    }

    property var mockKwin: QtObject {
        property var activeWindow: null
        function windowList(): var {
            return root.windows;
        }
        function containsAtBoundary(haystack: string, needle: string): bool {
            if (needle === "")
                return false;
            let from = 0;
            while (from <= haystack.length - needle.length) {
                const at = haystack.indexOf(needle, from);
                if (at < 0)
                    return false;
                const before = at > 0 ? haystack[at - 1] : "";
                const after = haystack[at + needle.length] ?? "";
                if (!/[a-z0-9]/.test(before) && !/[a-z0-9]/.test(after))
                    return true;
                from = at + 1;
            }
            return false;
        }
        function classNamesApp(cls: string, names: var): bool {
            const normalise = name => String(name ?? "").toLowerCase().replace(/\.desktop$/, "");
            const klass = normalise(cls);
            if (klass === "")
                return false;
            const list = Array.isArray(names) ? names : [names];
            for (let i = 0; i < list.length; ++i) {
                const name = normalise(list[i]);
                if (name === "")
                    continue;
                if (name === klass)
                    return true;
                if (root.mockKwin.containsAtBoundary(name, klass)
                        || root.mockKwin.containsAtBoundary(klass, name))
                    return true;
            }
            return false;
        }
        function raiseWindow(address: string): void {
            root.lastFocused = address;
        }
        function focusWindow(address: string): void {
            root.lastFocused = address;
        }
    }

    property var mockDesktopEntries: QtObject {
        property var applications: ({ values: [] })
        function heuristicLookup(name: string): var {
            if (name === "firefox" || name === "org.mozilla.firefox")
                return { id: "firefox.desktop" };
            if (name === "org.telegram.desktop" || name === "telegram.desktop")
                return { id: "org.telegram.desktop.desktop", name: "Telegram", startupClass: "TelegramDesktop" };
            if (name === "caelestia-shell" || name === "Caelestia")
                return { id: "caelestia-shell.desktop" };
            return null;
        }
    }

    function createNotif(props: var): var {
        return {
            actions: props.actions ?? [],
            shellRaised: props.shellRaised ?? false,
            appName: props.appName ?? "",
            appIcon: props.appIcon ?? "",
            desktopEntry: props.desktopEntry ?? "",
            hints: props.hints ?? ({}),
            appCandidates: function(): var {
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
                push(this.desktopEntry);
                push(this.hints?.["desktop-entry"]);
                push(this.appIcon);
                push(this.appName);
                return names;
            },
            appEntry: function(): var {
                const DesktopEntries = root.mockDesktopEntries;
                const names = this.appCandidates();
                for (let i = 0; i < names.length; i++) {
                    const entry = DesktopEntries.heuristicLookup(names[i]);
                    if (entry)
                        return entry;
                }
                const apps = DesktopEntries.applications?.values ?? [];
                for (let i = 0; i < apps.length; i++) {
                    const entry = apps[i];
                    if (!entry)
                        continue;
                    if ([entry.id, entry.startupClass ?? ""].some(id => names.some(name => root.mockKwin.classNamesApp(id, [name]))))
                        return entry;
                }
                return null;
            },
            appWindows: function(entry: var): var {
                const wins = root.windows ?? [];
                if (wins.length === 0)
                    return [];
                const names = this.appCandidates();
                if (entry)
                    names.push(entry.id, entry.startupClass ?? "", entry.name ?? "");
                if (names.length === 0)
                    return [];
                return wins.filter(w => w && root.mockKwin.classNamesApp(w.class ?? "", names));
            },
            activateApp: function(): bool {
                if (this.shellRaised)
                    return false;

                const lowerApp = (this.appName ?? "").toLowerCase();
                if (lowerApp === "notify-send"
                        || lowerApp.startsWith("caelestia")
                        || lowerApp === "screenshot"
                        || lowerApp === "color picker")
                    return false;

                const desktopHint = this.desktopEntry || this.hints?.["desktop-entry"];
                if (desktopHint && desktopHint.toLowerCase().startsWith("caelestia"))
                    return false;

                const entry = this.appEntry();
                if (!entry || entry.id.includes("caelestia-shell"))
                    return false;

                const wins = this.appWindows(entry);
                if (wins.length > 0) {
                    const activeAddr = root.mockKwin.activeWindow?.address ? String(root.mockKwin.activeWindow.address) : "";
                    const target = wins.find(w => !w.minimized && (w.focused || String(w.address) === activeAddr))
                        ?? wins.find(w => !w.minimized)
                        ?? wins[0];
                    const address = target?.address ? String(target.address) : "";
                    if (address.length > 0) {
                        root.mockKwin.raiseWindow(address);
                        root.mockKwin.focusWindow(address);
                        return true;
                    }
                }

                root.mockLaunch.launchEntry(entry);
                return true;
            },
            activate: function(): bool {
                const action = this.actions.find(a => a.identifier === "default")
                    ?? this.actions.find(a => a.identifier === "open")
                    ?? this.actions.find(a => a.identifier === "run")
                    ?? (this.actions.length === 1 ? this.actions[0] : null);
                if (action)
                    action.invoke();

                const appActivated = this.activateApp();
                return !!action || appActivated;
            }
        };
    }

    Component.onCompleted: {
        let actionInvoked = false;
        const n1 = createNotif({
            appName: "Firefox",
            actions: [{ identifier: "default", invoke: () => { actionInvoked = true; } }]
        });
        print("T1_ACTION:" + n1.activate() + ":" + actionInvoked + ":" + root.lastLaunched);

        root.lastLaunched = null;
        const n2 = createNotif({
            appName: "Firefox",
            hints: { "desktop-entry": "firefox" }
        });
        print("T2_LAUNCH:" + n2.activate() + ":" + root.lastLaunched);

        const n3 = createNotif({
            appName: "Caelestia",
            shellRaised: true
        });
        print("T3_SHELL_RAISED:" + n3.activate());

        const n4 = createNotif({
            appName: "notify-send"
        });
        print("T4_NOTIFY_SEND:" + n4.activate());

        const n5 = createNotif({
            appName: "Caelestia Update"
        });
        print("T5_CAELESTIA_UPDATE:" + n5.activate());

        const n6 = createNotif({
            appName: "RandomApp",
            hints: { "desktop-entry": "caelestia-shell" }
        });
        print("T6_SHELL_ENTRY_BLOCKED:" + n6.activate());

        let openInvoked = false;
        root.lastLaunched = null;
        const n7 = createNotif({
            appName: "Screenshot",
            actions: [{ identifier: "open", invoke: () => { openInvoked = true; } }, { identifier: "folder", invoke: () => {} }]
        });
        print("T7_OPEN_ACTION:" + n7.activate() + ":" + openInvoked + ":" + root.lastLaunched);

        root.windows = [{ address: "0x11", class: "org.telegram.desktop", minimized: false }];
        root.lastFocused = null;
        root.lastLaunched = null;
        let telegramAction = false;
        const n8 = createNotif({
            appName: "Telegram Desktop",
            desktopEntry: "org.telegram.desktop",
            actions: [{ identifier: "default", invoke: () => { telegramAction = true; } }]
        });
        print("T8_ACTION_FOCUS:" + n8.activate() + ":" + telegramAction + ":" + root.lastFocused + ":" + root.lastLaunched);

        root.windows = [];
        root.lastFocused = null;
        root.lastLaunched = null;
        telegramAction = false;
        const n9 = createNotif({
            appName: "Telegram Desktop",
            desktopEntry: "org.telegram.desktop",
            actions: [{ identifier: "default", invoke: () => { telegramAction = true; } }]
        });
        print("T9_ACTION_TRAY_LAUNCH:" + n9.activate() + ":" + telegramAction + ":" + root.lastFocused + ":" + root.lastLaunched);

        root.windows = [{ address: "0x12", class: "org.telegram.desktop", minimized: true }];
        root.lastFocused = null;
        root.lastLaunched = null;
        const n10 = createNotif({
            appName: "Telegram Desktop",
            hints: { "desktop-entry": "org.telegram.desktop" }
        });
        print("T10_TITLE_CLASS_FOCUS:" + n10.activate() + ":" + root.lastFocused + ":" + root.lastLaunched);

        Qt.quit();
    }
}
EOF

    output="$(QT_FORCE_STDERR_LOGGING=1 QT_LOGGING_TO_CONSOLE=1 QT_QPA_PLATFORM=offscreen qml6 -a core "$tmp_qml" 2>&1 || true)"
    rm -f "$tmp_qml"

    assert_contains "$output" "T1_ACTION:true:true:firefox.desktop" "default action must be invoked and the app opened"
    assert_contains "$output" "T2_LAUNCH:true:firefox.desktop" "desktop app must be launched for regular apps"
    assert_contains "$output" "T3_SHELL_RAISED:false" "shellRaised notifications must never launch apps"
    assert_contains "$output" "T4_NOTIFY_SEND:false" "notify-send must not launch apps"
    assert_contains "$output" "T5_CAELESTIA_UPDATE:false" "caelestia CLI tools must not launch apps"
    assert_contains "$output" "T6_SHELL_ENTRY_BLOCKED:false" "caelestia-shell desktop entry must never be launched"
    assert_contains "$output" "T7_OPEN_ACTION:true:true:null" "open action fallback must be invoked without launching the internal app"
    assert_contains "$output" "T8_ACTION_FOCUS:true:true:0x11:null" "Telegram's default action must still raise its existing window"
    assert_contains "$output" "T9_ACTION_TRAY_LAUNCH:true:true:null:org.telegram.desktop.desktop" "a tray-only Telegram must be launched even when its action was invoked"
    assert_contains "$output" "T10_TITLE_CLASS_FOCUS:true:0x12:null" "appName must match a differently spelled window class"
}

run_tests
