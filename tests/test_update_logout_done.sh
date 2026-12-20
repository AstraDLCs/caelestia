#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROBE="$REPO_ROOT/shell/scripts/logged_in_since.sh"
CHECKER="$REPO_ROOT/shell/services/UpdateChecker.qml"

# Runs the probe against a record written at <written> while systemctl reports the
# graphical session started at <started> (empty: systemctl knows no such session).
probe_status() {
    local written="$1" started="$2" tmp
    tmp="$(new_tmpdir)"
    printf 'ok|abc1234|0|1\n' > "$tmp/last-update"
    touch -d "@$written" "$tmp/last-update"
    if [[ -n "$started" ]]; then
        stub_bin "$tmp/bin" systemctl "printf '@%s\n' '$started'"
    else
        stub_bin "$tmp/bin" systemctl "exit 1"
    fi
    PATH="$tmp/bin:$PATH" sh "$PROBE" "$tmp/last-update"
    printf '%s' "$?"
}

test_a_login_after_the_update_finishes_the_logout() {
    assert_status 0 "$(probe_status 1700000000 1700000100)" "a session started after the record has loaded the new shell"
}

test_the_session_the_update_ran_in_still_needs_the_logout() {
    assert_status 1 "$(probe_status 1700000100 1700000000)" "the session that ran the update has not logged out yet"
}

test_an_unknown_session_start_keeps_asking() {
    assert_status 1 "$(probe_status 1700000000 "")" "without a session start the logout is still asked for"
    local tmp
    tmp="$(new_tmpdir)"
    sh "$PROBE" "$tmp/missing"
    assert_status 1 "$?" "a missing record answers no"
}

test_the_shell_asks_the_probe_before_asking_for_a_logout() {
    assert_file_contains "$CHECKER" 'scripts/logged_in_since.sh' "the checker runs the probe"
    assert_file_contains "$CHECKER" 'loggedInSinceProcess.running = true' "a record that asks for a logout is checked"
}

run_tests
