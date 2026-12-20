#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NOTIF_DATA="$REPO_ROOT/shell/services/NotifData.qml"
NOTIF_QUERY="$REPO_ROOT/shell/services/notifquery.js"
NOTIF_POPUP="$REPO_ROOT/shell/modules/notifications/Notification.qml"
NOTIF_SIDEBAR="$REPO_ROOT/shell/modules/sidebar/Notif.qml"
NOTIF_ACTIONS="$REPO_ROOT/shell/modules/sidebar/NotifActionList.qml"

check_notif_query() { check_js "$1" "$NOTIF_QUERY" Query "$2"; }

test_notif_data_defines_sanitization_invariants() {
    local content
    content="$(cat "$NOTIF_DATA")"

    assert_contains "$content" 'readonly property string displayBody: NotifQuery.isChromiumSender(appName, hints?.["desktop-entry"]) ? NotifQuery.stripOrigin(body) : body' \
        "displayBody should strip a Chromium origin via notifquery.js"
    assert_contains "$content" 'readonly property string bodyStyled: notif.cleanBody(displayBody)' \
        "NotifData should declare bodyStyled property"
    assert_contains "$content" 'readonly property string bodyPlain: notif.cleanPreview(displayBody)' \
        "NotifData should compute bodyPlain via cleanPreview"
    assert_contains "$content" 'function cleanBody(raw: string): string' \
        "cleanBody typed function should exist on NotifData"
    assert_contains "$content" 'function cleanPreview(raw: string): string' \
        "cleanPreview typed function should exist on NotifData"
    assert_not_contains "$content" 'function stripOrigin' \
        "stripOrigin belongs in notifquery.js, where check_js can run it"
    assert_contains "$content" 'import "notifquery.js" as NotifQuery' \
        "NotifData should use the shared query module"
}

test_chromium_origin_is_stripped_and_plain_text_is_left_alone() {
    check_notif_query "a Chromium origin prefix is dropped, and ordinary text is not" '
const link = "<a href=\"https://web.whatsapp.com/\">web.whatsapp.com</a>\n\nHello from Alice";
assert.strictEqual(Query.stripOrigin(link), "Hello from Alice", "the linked origin line is dropped");
assert.strictEqual(Query.stripOrigin("web.whatsapp.com/\n\nHello"), "Hello", "a bare origin line is dropped too");
assert.strictEqual(Query.stripOrigin("example.com is down again"), "example.com is down again", "a domain in a sentence stays");
assert.strictEqual(Query.stripOrigin("localhost:8080\nmsg"), "localhost:8080\nmsg", "localhost is not a public origin");
assert.strictEqual(Query.stripOrigin("Hi\nthere"), "Hi\nthere", "an ordinary first line stays");
assert.strictEqual(Query.stripOrigin("1.2.3\nrelease notes"), "1.2.3\nrelease notes", "a numeric prefix is not a host");
assert.strictEqual(Query.stripOrigin("U.S\nmarkets rallied"), "U.S\nmarkets rallied", "a one-letter TLD is not a host");
assert.strictEqual(Query.stripOrigin(""), "", "an empty body stays empty");
'
}

test_chromium_is_detected_from_the_desktop_entry() {
    check_notif_query "the sender is identified by desktop-entry, not a loose app name" '
assert.strictEqual(Query.isChromiumSender("Google Chrome", "google-chrome"), true, "Chrome desktop-entry matches");
assert.strictEqual(Query.isChromiumSender("Chromium", "org.chromium.Chromium"), true, "the Flatpak id matches");
assert.strictEqual(Query.isChromiumSender("WhatsApp", "chrome-ncldbpboclgbmingbdcecahogdcbghmn-Default"), true, "a Chrome web app keeps a chrome- entry");
assert.strictEqual(Query.isChromiumSender("Brave", "brave-browser"), true, "Brave is Chromium-based");
assert.strictEqual(Query.isChromiumSender("Google Chrome", ""), true, "the browser name is a fallback when the hint is missing");
assert.strictEqual(Query.isChromiumSender("WhatsApp", ""), false, "a web app name alone is not enough");
assert.strictEqual(Query.isChromiumSender("WhatsApp", "whatsapp"), false, "a non-Chrome entry is not stripped");
assert.strictEqual(Query.isChromiumSender("Some Chromium Theme", ""), false, "chrom in an unrelated name is not enough");
'
}

test_preview_does_not_swallow_math_or_shell_brackets() {
    local test_script output
    test_script='import QtQml; import "'"$NOTIF_DATA"'" as ND; QtObject { id: root; property var comp: Qt.createComponent("'"$NOTIF_DATA"'"); Component.onCompleted: { var obj = comp.createObject(root, { body: "Run <(cmd) count < 10 and max > 5" }); console.log("RESULT:" + obj.bodyPlain); Qt.quit(); } }'

    if command -v qml6 >/dev/null 2>&1; then
        output="$(qml6 -a core <(printf '%s\n' "$test_script") 2>&1 || true)"
        if printf '%s\n' "$output" | grep -q 'RESULT:'; then
            assert_contains "$output" "RESULT:Run <(cmd) count < 10 and max > 5" \
                "cleanPreview must not erase text between angle brackets"
        fi
    fi
}

test_views_bind_model_properties_and_preserve_guards() {
    local popup sidebar
    popup="$(cat "$NOTIF_POPUP")"
    sidebar="$(cat "$NOTIF_SIDEBAR")"

    assert_contains "$popup" 'text: root.modelData.bodyPlain' \
        "popup bodyPreview should bind modelData.bodyPlain"
    assert_contains "$popup" 'text: root.modelData.bodyStyled' \
        "popup body should bind modelData.bodyStyled"
    assert_contains "$popup" 'textFormat: Text.StyledText' \
        "popup body should use StyledText"
    assert_contains "$popup" 'root.modelData.materialIcon || Icons.getNotifIcon' \
        "popup should preserve materialIcon fallback"

    assert_contains "$sidebar" 'text: root.modelData?.bodyPlain ?? ""' \
        "sidebar compactBody should bind modelData.bodyPlain"
    assert_contains "$sidebar" 'text: root.modelData?.bodyStyled' \
        "sidebar bodyText should bind modelData.bodyStyled"
    assert_contains "$sidebar" 'if (!Visibilities.sidebarPinned)' \
        "sidebar should check sidebarPinned before closing on link click"

    assert_not_contains "$popup" 'Sanitizer.js' "Notification.qml must not import Sanitizer.js"
    assert_not_contains "$sidebar" 'Sanitizer.js' "Notif.qml must not import Sanitizer.js"
    assert_file_missing "$REPO_ROOT/shell/modules/common/Sanitizer.js"

    assert_contains "$popup" 'Quickshell.clipboardText = root.modelData.displayBody;' \
        "the popup copy button should copy the displayed body, without the origin line"
    assert_contains "$(cat "$NOTIF_ACTIONS")" 'Quickshell.clipboardText = root.notif.displayBody;' \
        "the sidebar copy action should copy the displayed body, without the origin line"
}

run_tests
