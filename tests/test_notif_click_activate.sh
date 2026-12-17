#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTIF_DATA="$REPO_ROOT/shell/services/NotifData.qml"
NOTIF_APP="$REPO_ROOT/shell/services/notifapp.js"
NOTIF_POPUP="$REPO_ROOT/shell/modules/notifications/Notification.qml"
SWIPE_DELEGATE="$REPO_ROOT/shell/modules/sidebar/NotifSwipeDelegate.qml"
NOTIF_ACTION_LIST="$REPO_ROOT/shell/modules/sidebar/NotifActionList.qml"
NOTIFS_SCHEMA="$REPO_ROOT/shell/plugin/src/Caelestia/Config/notifsconfig.hpp"
export NOTIF_APP

check_notif_app() {
    check_js "$1" "$NOTIF_APP" NotifApp "$2"
}

notif_app_loader() {
    cat <<'EOF'
const appSrc = fs.readFileSync(process.env.NOTIF_APP, "utf8").replace(/^\.pragma library$/m, "");
const appKeys = [...appSrc.matchAll(/^(?:function|var) (\w+)/gm)].map(m => m[1]);
globalThis.NotifApp = new Function(appSrc + "\nreturn {" + appKeys.join(",") + "};")();
EOF
}

test_click_activation_is_on_by_default() {
    local schema
    schema="$(cat "$NOTIFS_SCHEMA")"

    assert_contains "$schema" 'CONFIG_GLOBAL_PROPERTY(bool, actionOnClick, true)' \
        "clicking a notification must activate it by default"
}

test_notif_data_uses_shared_action_policy() {
    local content
    content="$(cat "$NOTIF_DATA")"

    assert_contains "$content" 'import "notifapp.js" as NotifApp' \
        "NotifData must use the shared notification app helper"
    assert_contains "$content" 'function activate(): bool' \
        "NotifData must define activate typed function"
    assert_contains "$content" 'function activateApp(): bool' \
        "NotifData must define activateApp typed function"
    assert_contains "$content" 'function invokeAction(action: var): void' \
        "NotifData must define invokeAction typed function"
    assert_contains "$content" 'NotifApp.primaryAction(actions)' \
        "card clicks must use the shared primary action order"
    assert_contains "$content" 'NotifApp.opensApp(action)' \
        "action buttons must use the shared opening-action predicate"
    assert_contains "$content" 'NotifApp.findEntry(' \
        "app resolution must live in the shared helper"
    assert_contains "$content" 'NotifApp.matchingWindows(' \
        "window matching must live in the shared helper"
    assert_contains "$content" 'Kwin.focusWindow(address);' \
        "an existing app window must be focused before launching another instance"
    assert_not_contains "$content" 'Kwin.raiseWindow' \
        "focusWindow already raises the window"
}

test_primary_action_buttons_focus_the_app() {
    local popup actions
    popup="$(cat "$NOTIF_POPUP")"
    actions="$(cat "$NOTIF_ACTION_LIST")"

    assert_contains "$popup" 'root.modelData?.invokeAction(modelData)' \
        "the popup action button must go through invokeAction"
    assert_contains "$actions" 'root.notif.invokeAction(action.modelData)' \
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

test_sender_candidates_are_normalised_and_filtered() {
    check_notif_app "sender candidates are normalised and filtered" '
const cands = NotifApp.candidates("org.telegram.desktop", "", "telegram", "Telegram Desktop");
assert.deepStrictEqual(cands, ["org.telegram.desktop", "telegram", "telegram desktop", "telegram-desktop", "telegram.desktop", "telegramdesktop"]);
assert.deepStrictEqual(NotifApp.candidates("/usr/share/icons/app.png", "file:///tmp/app", "x", "A"), []);
'
}

test_entry_resolution_tries_candidates_then_identity_fields() {
    check_notif_app "desktop entries resolve from ids, classes and names" '
const match = (cls, ids) => ids.some(id => {
    const c = String(cls ?? "").toLowerCase().replace(".desktop", "");
    const n = String(id ?? "").toLowerCase();
    return c === n || c.includes(n) || n.includes(c);
});
const telegram = { id: "org.telegram.desktop.desktop", startupClass: "TelegramDesktop", name: "Telegram" };
const files = { id: "org.gnome.Nautilus.desktop", startupClass: "org.gnome.Nautilus", name: "Files" };
const looked = [];
const found = NotifApp.findEntry(["org.telegram.desktop", "telegram"], id => {
    looked.push(id);
    return id === "org.telegram.desktop" ? telegram : null;
}, [telegram, files], match);
assert.strictEqual(found, telegram);
assert.deepStrictEqual(looked, ["org.telegram.desktop"], "lookup stops at the first hit");
assert.strictEqual(NotifApp.findEntry(["telegramdesktop"], () => null, [telegram], match), telegram, "id and startupClass are matched");
assert.strictEqual(NotifApp.findEntry(["files"], () => null, [files], match), files, "entry.name matches a display-name-only sender");
assert.strictEqual(NotifApp.findEntry(["unknown"], () => null, [files], match), null);
'
}

test_window_matching_and_selection() {
    check_notif_app "window matching and selection prefer the right window" '
const match = (cls, ids) => ids.includes(cls);
const windows = [
    { address: "min", class: "org.telegram.desktop", minimized: true, focused: false },
    { address: "plain", class: "org.telegram.desktop", minimized: false, focused: false },
    { address: "focused", class: "org.telegram.desktop", minimized: false, focused: true }
];
const matches = NotifApp.matchingWindows(windows, ["org.telegram.desktop"], null, match);
assert.deepStrictEqual(matches.map(w => w.address), ["min", "plain", "focused"]);
const entry = { id: "org.telegram.desktop", startupClass: "org.telegram", name: "Telegram" };
assert.strictEqual(NotifApp.matchingWindows([{ class: "org.telegram.desktop" }], ["other"], entry, match).length, 1, "entry identities join window matching");
assert.strictEqual(NotifApp.chooseWindow(windows, "").address, "focused");
assert.strictEqual(NotifApp.chooseWindow(windows, "plain").address, "plain");
assert.strictEqual(NotifApp.chooseWindow([windows[0], windows[1]], "").address, "plain");
assert.strictEqual(NotifApp.chooseWindow([windows[0]], "").address, "min");
assert.strictEqual(NotifApp.chooseWindow([], ""), null);
'
}

test_blocked_senders_and_entries_are_skipped() {
    check_notif_app "internal senders and entries are never activated" '
assert.strictEqual(NotifApp.isBlockedSender("notify-send", ""), true);
assert.strictEqual(NotifApp.isBlockedSender("Caelestia Update", ""), true);
assert.strictEqual(NotifApp.isBlockedSender("Screenshot", ""), true);
assert.strictEqual(NotifApp.isBlockedSender("Color Picker", ""), true);
assert.strictEqual(NotifApp.isBlockedSender("RandomApp", "caelestia-shell"), true);
assert.strictEqual(NotifApp.isBlockedSender("Firefox", "firefox"), false);
assert.strictEqual(NotifApp.isBlockedEntry(null), true);
assert.strictEqual(NotifApp.isBlockedEntry({ id: "caelestia-shell.desktop" }), true);
assert.strictEqual(NotifApp.isBlockedEntry({ id: "firefox.desktop" }), false);
'
}

test_action_policy_is_shared() {
    check_notif_app "primary action selection and opening policy are shared" '
const reply = { identifier: "reply" };
const def = { identifier: "default" };
const open = { identifier: "open" };
const runThis = { identifier: "run" };
assert.strictEqual(NotifApp.primaryAction([reply, open, def]), def);
assert.strictEqual(NotifApp.primaryAction([reply, runThis, open]), open);
assert.strictEqual(NotifApp.primaryAction([reply, runThis]), runThis);
assert.strictEqual(NotifApp.primaryAction([reply]), reply, "a sole action is the card fallback");
assert.strictEqual(NotifApp.primaryAction([]), null);
assert.strictEqual(NotifApp.opensApp(def), true);
assert.strictEqual(NotifApp.opensApp(open), true);
assert.strictEqual(NotifApp.opensApp(runThis), true);
assert.strictEqual(NotifApp.opensApp(reply), false, "a sole non-opening action must not activate the app");
assert.strictEqual(NotifApp.opensApp(null), false);
'
}

test_card_click_delegates_action_to_invoke_action() {
    local loader
    loader="$(notif_app_loader)"
    check_qml_function "the card click delegates actions through invokeAction" "$NOTIF_DATA" activate "$loader
const action = { identifier: 'reply' };
globalThis.actions = [action];
let delegated = null;
let appCalls = 0;
globalThis.notif = {
    invokeAction: a => { delegated = a; },
    activateApp: () => { appCalls++; return true; }
};
assert.strictEqual(activate(), true);
assert.strictEqual(delegated, action);
assert.strictEqual(appCalls, 0, 'an action must not activate the app directly from activate()');
globalThis.actions = [];
globalThis.notif = {
    invokeAction: () => assert.fail('unexpected action delegation'),
    activateApp: () => { appCalls++; return false; }
};
assert.strictEqual(activate(), false);
assert.strictEqual(appCalls, 1, 'the no-action path returns activateApp()');
"
}

test_invoke_action_only_opens_the_app_for_opening_actions() {
    local loader
    loader="$(notif_app_loader)"
    check_qml_function "non-opening actions do not activate the app" "$NOTIF_DATA" invokeAction "$loader
let invoked = 0;
let appCalls = 0;
globalThis.notif = { activateApp: () => { appCalls++; return true; } };
invokeAction({ identifier: 'reply', invoke: () => { invoked++; } });
assert.strictEqual(invoked, 1);
assert.strictEqual(appCalls, 0, 'a non-opening action must not activate the app');
for (const identifier of ['default', 'open', 'run'])
    invokeAction({ identifier, invoke: () => {} });
assert.strictEqual(appCalls, 3, 'default, open and run activate the app');
invokeAction(null);
assert.strictEqual(appCalls, 3, 'a missing action is ignored');
"
}

test_activate_app_focuses_or_launches_the_resolved_app() {
    local loader
    loader="$(notif_app_loader)"
    check_qml_function "activateApp focuses an existing window or launches the entry" "$NOTIF_DATA" activateApp "$loader
const match = (cls, ids) => ids.some(id => {
    const c = String(cls ?? '').toLowerCase().replace('.desktop', '');
    const n = String(id ?? '').toLowerCase();
    return c === n || c.includes(n) || n.includes(c);
});
const telegram = { id: 'org.telegram.desktop.desktop', startupClass: 'TelegramDesktop', name: 'Telegram' };
const files = { id: 'org.gnome.Nautilus.desktop', startupClass: 'org.gnome.Nautilus', name: 'Files' };
const launched = [];
const focused = [];
globalThis.Launch = { launchEntry: entry => { launched.push(entry.id); } };
globalThis.DesktopEntries = {
    heuristicLookup: id => (id === 'org.telegram.desktop' ? telegram : null),
    applications: { values: [telegram, files] }
};
globalThis.Kwin = {
    classNamesApp: match,
    windowList: [],
    activeWindow: null,
    focusWindow: address => { focused.push(address); }
};
globalThis.shellRaised = false;
globalThis.hints = {};
globalThis.desktopEntry = 'org.telegram.desktop';
globalThis.appIcon = 'telegram';
globalThis.appName = 'Telegram Desktop';
assert.strictEqual(activateApp(), true);
assert.deepStrictEqual(launched, ['org.telegram.desktop.desktop']);
assert.deepStrictEqual(focused, []);
globalThis.Kwin.windowList = [{ address: '0x11', class: 'org.telegram.desktop', minimized: false, focused: false }];
globalThis.Kwin.activeWindow = null;
launched.length = 0;
assert.strictEqual(activateApp(), true);
assert.deepStrictEqual(focused, ['0x11']);
assert.deepStrictEqual(launched, []);
globalThis.Kwin.windowList = [];
focused.length = 0;
launched.length = 0;
globalThis.desktopEntry = '';
globalThis.appIcon = 'system-file-manager';
globalThis.appName = 'Files';
globalThis.DesktopEntries.heuristicLookup = () => null;
assert.strictEqual(activateApp(), true);
assert.deepStrictEqual(launched, ['org.gnome.Nautilus.desktop'], 'entry.name resolves display-name-only senders');
globalThis.DesktopEntries.heuristicLookup = id => (id === 'org.telegram.desktop' ? telegram : null);
globalThis.appName = 'notify-send';
globalThis.desktopEntry = '';
launched.length = 0;
assert.strictEqual(activateApp(), false);
assert.deepStrictEqual(launched, []);
globalThis.appName = 'RandomApp';
globalThis.desktopEntry = 'caelestia-shell';
assert.strictEqual(activateApp(), false);
globalThis.desktopEntry = 'org.telegram.desktop';
globalThis.appName = 'Telegram Desktop';
globalThis.shellRaised = true;
assert.strictEqual(activateApp(), false);
"
}

run_tests