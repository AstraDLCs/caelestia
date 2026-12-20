#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PILL="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/components/PasswordPill.qml"
LOCKSCREEN="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/LockScreen.qml"
LOCKSCREEN_UI="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/LockScreenUi.qml"

test_the_reveal_starts_hidden() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'property bool showPassword: false' "the pill should start without the password revealed"
}

test_typing_replaces_the_shapes_with_the_password() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'visible: !root.showPassword' "the shape list should hide while the password is shown"
    assert_contains "$qml" 'echoMode: root.showPassword ? TextInput.Normal : TextInput.NoEcho' "the input should render plain text while revealed"
    assert_contains "$qml" 'color: root.showPassword ? root.clSurfaceFg : "transparent"' "the input should only draw its text while revealed"
    assert_not_contains "$qml" 'text: root.showPassword ? passwordBox.text : ""' "the reveal should not be a separate read-only text"
}

test_the_leading_icon_toggles_the_reveal() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" '"visibility"' "the icon should show the visibility glyph while revealed"
    assert_contains "$qml" 'if (!root.canReveal)' "the icon should guard the reveal toggle"
    assert_contains "$qml" 'root.showPassword = !root.showPassword;' "the icon should toggle the reveal"
    assert_contains "$qml" 'root.focusInput();' "toggling the reveal should keep the field focused"
    assert_contains "$qml" 'readonly property bool canReveal: !root.pamTimeout' "the reveal should be closed while an attempt is in flight"
}

test_the_revealed_password_supports_selection() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'selectByMouse: true' "the revealed password should be mouse-selectable"
    assert_contains "$qml" 'selectionColor: Qt.alpha(root.clPrimary, 0.4)' "the selection should follow the lock palette"
    assert_contains "$qml" 'selectedTextColor: root.clSurfaceFg' "selected text should stay readable"
    assert_contains "$qml" 'cursorVisible: root.showPassword && passwordBox.text.length > 0' "the revealed field should only use its text cursor once there is text"
    assert_not_contains "$qml" 'cursorDelegate: Item {}' "the hidden empty cursor delegate must not hide the revealed cursor"
    assert_eq "1" "$(printf '%s\n' "$qml" | grep -c '^[[:space:]]*cursorDelegate:')" "the input must set cursorDelegate exactly once"
}

test_clicking_the_pill_focuses_and_appends() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'passwordBox.cursorPosition = passwordBox.text.length;' "focusing should put the cursor at the end"
    assert_contains "$qml" 'id: inputClickArea' "a click target should cover the hidden input area"
    assert_contains "$qml" 'function activateInput() {' "the pill should expose one activation path"
    assert_contains "$qml" 'root.editing = true;' "clicking the pill should enter the editing state"
    assert_eq "2" "$(printf '%s\n' "$qml" | grep -c 'onClicked: root.activateInput()')" "both the pill background and hidden input click target should activate the field"
}

test_clicking_the_pill_animates_placeholder_and_caret() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'property bool editing: false' "the pill should track whether it is being edited"
    assert_contains "$qml" 'implicitWidth: (root.editing || passwordBox.text.length > 0) ? expandedWidth : collapsedWidth' "clicking the pill should expand it with the existing width animation"
    assert_contains "$qml" 'opacity: (root.pamTimeout || root.lockoutActive) ? 1 : ((root.editing || passwordBox.text.length > 0) ? 0 : 1)' "entering editing should hide the placeholder"
    assert_contains "$qml" 'Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }' "the placeholder should fade out"
    assert_contains "$qml" 'Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }' "the placeholder should settle out"
    assert_contains "$qml" 'id: caret' "a focused field should show a caret"
    assert_contains "$qml" 'id: blinkTimer' "the caret should blink"
    assert_contains "$qml" 'anchors.verticalCenter: parent.verticalCenter' "the caret should be vertically centred beside the shapes"
    assert_contains "$qml" 'x: charList.count > 0' "the caret should follow the end of the typed shape list"
    assert_contains "$qml" '(parent.width + charList.width) / 2' "the caret should sit after the last shape"
    assert_contains "$qml" 'visible: root.editing && passwordBox.activeFocus && !root.showPassword' "the caret should stay visible while typing masked icons"
    assert_contains "$qml" 'onShowPasswordChanged: {' "the reveal state should still reset selection"
}

test_hiding_the_reveal_clears_any_selection() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'onShowPasswordChanged: {' "hiding the reveal should clear the selection"
    assert_contains "$qml" 'passwordBox.deselect();' "a hidden selection must not survive until the next keystroke"
}

test_the_reveal_clears_with_the_password() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'if (text.length === 0) root.showPassword = false;' "emptying the field should close the reveal"
    assert_contains "$qml" $'function clearPassword() {\n        root.isError = false;\n        errorResetTimer.stop();\n        root.editing = false;\n        root.showPassword = false;' "clearing the password should collapse and close the reveal"
    assert_contains "$qml" 'root.editing = false;' "clearing the password should return to the placeholder"
}

test_emptied_pill_collapses_when_focus_leaves() {
    local qml ui
    qml="$(cat "$PILL")"
    ui="$(cat "$LOCKSCREEN_UI")"

    assert_contains "$qml" $'    function collapseInput() {\n        if (passwordBox.text.length > 0)\n            return;\n        root.showPassword = false;\n        root.editing = false;\n    }' "collapseInput should only close the pill when the password is empty"
    assert_contains "$qml" $'    onActiveFocusChanged: {\n        if (activeFocus) {\n            root.focusInput();\n        } else {\n            root.collapseInput();\n        }\n    }' "leaving the pill should collapse an emptied field"
    assert_contains "$ui" 'activePasswordPill.collapseInput();' "clicking outside the pill should also collapse an emptied field"
}

test_fingerprint_hint_and_unenrolled_icon_are_gated() {
    local qml ui
    qml="$(cat "$PILL")"
    ui="$(cat "$LOCKSCREEN_UI")"

    assert_contains "$ui" 'property bool fprintEnrolled: false' "fingerprint availability should default to unenrolled"
    assert_contains "$ui" 'readonly property bool fprintSupported: enableFprint && Boolean(authenticator.authenticatorTypes & ScreenLocker.Authenticator.Fingerprint)' "fingerprint support should come from the authenticator"
    assert_contains "$ui" 'readonly property bool hasFingerprint: fprintSupported && fprintEnrolled && (fprintTries < maxFprintTries)' "the fingerprint icon should require an enrolled fingerprint"
    assert_contains "$ui" 'fprintd-list "$(id -un)"' "enrollment should be probed with fprintd-list"
    assert_contains "$ui" 'stdout.indexOf("Fingerprints for user") !== -1' "the probe should detect enrolled fingers"
    assert_not_contains "$ui" '(or scan your fingerprint on the reader)' "the fingerprint usage hint should be removed"
    assert_not_contains "$ui" 'id: fpHint' "the landscape fingerprint hint should be removed"
    assert_not_contains "$ui" 'id: portraitFpHint' "the portrait fingerprint hint should be removed"
    assert_contains "$qml" '(root.hasFingerprint ? "fingerprint" : "lock")' "the pill should fall back to the lock icon without an enrolled fingerprint"
    assert_contains "$qml" 'root.hasFace ? "face"' "the face icon should take priority when a face provider is ready"
}

test_face_status_replaces_the_icon_and_placeholder() {
    local qml ui

    qml="$(cat "$PILL")"
    ui="$(cat "$LOCKSCREEN_UI")"

    assert_contains "$qml" 'property bool hasFace: false' "the pill should track face availability"
    assert_contains "$qml" 'property bool faceActive: false' "and whether face auth is running"
    assert_contains "$qml" 'property bool faceDisabledDueToTries: false' "and whether it ran out of attempts"
    assert_contains "$qml" 'qsTr("Scanning face...")' "the placeholder should mention face scanning"
    assert_contains "$qml" 'visible: root.isAuthenticating || root.faceActive' "the spinner should run during face scans"
    assert_contains "$qml" 'signal passwordEdited()' "typing should notify the auth handler"
    assert_contains "$ui" 'authHandler.startFaceAuth()' "an empty submit should start face auth"
    assert_contains "$ui" 'authHandler.triggerFaceOnWake()' "resuming from suspend should trigger face auth when configured"
}

test_hiding_the_lockscreen_clears_the_password() {
    local qml
    qml="$(cat "$LOCKSCREEN")"

    assert_contains "$qml" 'if (!viewVisible) {' "hiding the lockscreen should clear the password"
    assert_contains "$qml" 'root.clearPassword();' "hiding the lockscreen should clear the password state"
}

test_the_password_pill_restores_input_focus() {
    local qml
    qml="$(cat "$PILL")"

    assert_contains "$qml" 'function focusInput()' "the password pill should expose one focus path"
    assert_contains "$qml" 'if (activeFocus) {' "the input should refocus when the pill gains focus"
    assert_contains "$qml" 'root.collapseInput();' "the input should collapse when the pill loses focus"
    assert_contains "$qml" 'onClicked: root.activateInput()' "clicking the pill should refocus the input"
    assert_contains "$qml" 'if (root.focus)' "clearing and visibility changes must not focus an inactive orientation pill"
    assert_contains "$qml" 'onVisibleChanged: if (visible && root.focus) root.focusInput()' "showing the pill should only focus it when it is the active orientation"
    assert_contains "$qml" 'Component.onCompleted: if (root.focus) root.focusInput()' "startup should not give focus to the hidden portrait pill"
}

test_reopening_the_lockscreen_restores_input_focus() {
    local qml
    qml="$(cat "$LOCKSCREEN")"

    assert_contains "$qml" 'lockScreenUi.activePasswordPill.forceActiveFocus();' "reopening the lockscreen should focus the password pill"
}

test_auth_handler_defers_respond_to_avoid_dbus_prompt_race() {
    local auth_handler="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/components/AuthHandler.qml"
    local qml
    qml="$(cat "$auth_handler")"

    assert_contains "$qml" 'activeAuthenticator.pamTimeout' "AuthHandler should check pamTimeout when responding"
    assert_contains "$qml" 'activeAuthenticator.respond(pass)' "AuthHandler should respond with password"
}

test_auth_handler_maintains_backend_heartbeat_and_clean_cleanup() {
    local auth_handler="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/components/AuthHandler.qml"
    local qml
    qml="$(cat "$auth_handler")"

    assert_contains "$qml" 'id: backendHeartbeatTimer' "AuthHandler should maintain a backend heartbeat timer"
    assert_contains "$qml" 'activeAuthenticator.startAuthenticating()' "heartbeat timer should trigger startAuthenticating"
    assert_contains "$qml" 'activeAuthenticator.stopAuthenticating()' "AuthHandler should stop pending authenticator processes on success"
    assert_contains "$qml" 'onPamTimeoutChanged' "AuthHandler should handle onPamTimeoutChanged to flush queued passwords"
}

run_tests
