#!/usr/bin/env bash

# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HARNESS="$REPO_ROOT/tests/qml/lockscreen_auth/run.py"

have_harness_runtime() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 not installed"
        return 1
    fi
    if ! QT_QPA_PLATFORM=offscreen python3 - "$HARNESS" >/dev/null 2>&1 <<'PY'
import sys

try:
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQml import QQmlEngine  # noqa: F401
except ImportError:
    sys.exit(1)
QGuiApplication([])
PY
    then
        skip_test "PySide6 with a Qt platform plugin is not available"
        return 1
    fi
    return 0
}

expect_harness() {
    local message="$1" out status
    shift

    out="$(QT_QPA_PLATFORM=offscreen TMPDIR="${TMPDIR:-/tmp}" python3 "$HARNESS" "$@" 2>&1)"
    status=$?
    assert_status 0 "$status" "$message"
    [[ $status -eq 0 ]] || fail_with_output "$message" "$out"
}

test_an_idle_lock_screen_does_not_restart_the_prompt() {
    have_harness_runtime || return 0
    expect_harness "an idle lock screen must not restart a pending authentication" A
}

test_typing_does_not_restart_the_prompt() {
    have_harness_runtime || return 0
    expect_harness "typing the password must not restart a pending authentication" F
}

test_the_correct_password_unlocks() {
    have_harness_runtime || return 0
    expect_harness "the correct password must unlock on the first attempt and after a typo" B C
}

test_success_does_not_show_a_late_failure() {
    have_harness_runtime || return 0
    expect_harness "a successful unlock must not show a cancellation failure" M
}

test_a_failed_scan_does_not_discard_the_prompt() {
    have_harness_runtime || return 0
    expect_harness "a failed scan must not discard a waiting password prompt" G
}

test_a_prompt_less_prompt_change_still_allows_authenticating() {
    have_harness_runtime || return 0
    expect_harness "an empty prompt change must not block authentication" H
}

test_an_echo_on_prompt_holds_the_guard() {
    have_harness_runtime || return 0
    expect_harness "an echo-on prompt must not be restarted either" I
}

test_recreated_view_answers_an_already_open_prompt() {
    have_harness_runtime || return 0
    expect_harness "a recreated lock view must answer an already-open prompt" J
}

test_recreated_view_ignores_stale_prompt_after_failure() {
    have_harness_runtime || return 0
    expect_harness "a recreated lock view must start fresh after a failed attempt" K
}

test_idle_state_clears_stale_prompt_guard() {
    have_harness_runtime || return 0
    expect_harness "returning to Idle must clear promptPending before the next submit" L
}

test_face_authentication_unlocks() {
    have_harness_runtime || return 0
    expect_harness "a successful face scan must unlock" O
}

test_face_failure_falls_back_to_password() {
    have_harness_runtime || return 0
    expect_harness "a failed face scan must report the attempt and allow the password" P
}

test_face_attempt_limit_falls_back_to_password() {
    have_harness_runtime || return 0
    expect_harness "the configured face attempt limit must fall back to password" Q
}

test_password_typing_aborts_face_scan() {
    have_harness_runtime || return 0
    expect_harness "typing a password must abort a face scan" R
}

test_unavailable_face_provider_falls_back() {
    have_harness_runtime || return 0
    expect_harness "an unavailable face provider must fall back to password" S
}

test_resuming_triggers_face_authentication() {
    have_harness_runtime || return 0
    expect_harness "resuming from suspend must trigger face auth when configured" T
}

test_remembered_face_authenticator_is_normalized() {
    have_harness_runtime || return 0
    expect_harness "a remembered Face authenticator must be reset when unusable" U
}

test_face_failure_keeps_submitted_password() {
    have_harness_runtime || return 0
    expect_harness "a password submitted during a face scan must survive a failed scan" V
}

test_face_timeout_keeps_submitted_password() {
    have_harness_runtime || return 0
    expect_harness "a password submitted during a face scan must survive the watchdog fallback" X
}

test_recreated_face_scan_arms_watchdog() {
    have_harness_runtime || return 0
    expect_harness "a recreated lock view must arm the watchdog for an adopted face scan" W
}

run_tests
