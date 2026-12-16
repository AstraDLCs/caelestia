#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/update-state.sh"

require_git() {
    if command -v git >/dev/null 2>&1; then
        return 0
    fi
    skip_test "git is not installed"
    return 1
}

make_repo() {
    local dir="$1" version="$2"
    mkdir -p "$dir/.github"
    git -C "$dir" init -q -b main
    printf 'VERSION=%s\n' "$version" > "$dir/.github/version.env"
    git -C "$dir" add --all
    git -C "$dir" -c user.email=test@example.com -c user.name=Test commit -qm "init"
}

test_record_installed_revision_writes_commit_branch_and_version() {
    require_git || return 0
    local tmp status expected
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    expected="$(git -C "$tmp/repo" rev-parse HEAD)"

    record_installed_revision "$tmp/repo" "$tmp/config"
    status=$?

    assert_status 0 "$status" "recording the installed revision should succeed"
    assert_eq "$expected" "$(cat "$tmp/config/.current_commit")" ".current_commit should name the checked-out commit"
    assert_contains "$(cat "$tmp/config/.current_version")" "VERSION=v9.9.9" ".current_version should hold the checkout's VERSION"
    assert_eq "$tmp/repo" "$(cat "$tmp/config/.checkout")" \
        ".checkout should name the checkout the install came from, so the uninstaller is findable"
    assert_eq "$(git -C "$tmp/repo" rev-parse --abbrev-ref HEAD)" "$(cat "$tmp/config/.update_branch")" \
        ".update_branch should name the checked-out branch"
}

test_record_installed_revision_records_the_channel_the_updater_installed() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    git -C "$tmp/repo" checkout -q -b installed-dev-default
    git -C "$tmp/repo" branch -q -m installed-dev-default master

    record_installed_revision "$tmp/repo" "$tmp/config" dev
    status=$?

    assert_status 0 "$status" "recording the installed revision should succeed"
    assert_eq "dev" "$(cat "$tmp/config/.update_branch")" \
        ".update_branch should follow the installed channel, not the checkout's branch name"
}

test_record_installed_revision_does_nothing_when_the_build_was_skipped() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    mkdir -p "$tmp/config"
    printf 'previous-revision\n' > "$tmp/config/.current_commit"

    CAELESTIA_SKIP_BUILD=1 record_installed_revision "$tmp/repo" "$tmp/config"
    status=$?

    assert_status 1 "$status" "a skipped build has nothing to record"
    assert_eq "previous-revision" "$(cat "$tmp/config/.current_commit")" \
        "the recorded revision must keep describing the shell that is actually running"
    assert_file_missing "$tmp/config/.current_version"
    assert_file_missing "$tmp/config/.checkout"
}

test_record_installed_revision_reports_failure_outside_a_checkout() {
    local tmp status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/plain"

    record_installed_revision "$tmp/plain" "$tmp/config"
    status=$?

    assert_status 1 "$status" "a directory that is not a checkout has no revision to record"
    assert_file_missing "$tmp/config/.current_commit"
    assert_file_missing "$tmp/config/.checkout"
}

test_record_installed_revision_falls_back_to_the_commit_for_the_version() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    rm "$tmp/repo/.github/version.env"

    record_installed_revision "$tmp/repo" "$tmp/config"
    status=$?

    assert_status 0 "$status" "the version should still be recoverable from the commit"
    assert_contains "$(cat "$tmp/config/.current_version")" "VERSION=v9.9.9" \
        ".current_version should fall back to the committed version.env"
}

test_record_installed_revision_does_not_advance_when_the_channel_cannot_be_written() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    mkdir -p "$tmp/config/.update_branch"
    printf 'previous-revision\n' > "$tmp/config/.current_commit"

    record_installed_revision "$tmp/repo" "$tmp/config"
    status=$?

    assert_status 1 "$status" "an unwritable channel state must fail recording"
    assert_eq "previous-revision" "$(cat "$tmp/config/.current_commit")" \
        "the installed revision must not advance after a partial state write"
    assert_file_missing "$tmp/config/.checkout"
}

test_update_state_set_branch_accepts_only_channels() {
    local tmp status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config"

    update_state_set_branch "$tmp/config" "dev"
    assert_eq "dev" "$(cat "$tmp/config/.update_branch")" "dev is a valid channel"

    update_state_set_branch "$tmp/config" "main"
    assert_eq "main" "$(cat "$tmp/config/.update_branch")" "main is a valid channel"

    update_state_set_branch "$tmp/config" "feature/foo"
    status=$?
    assert_status 1 "$status" "a non-channel branch must be rejected"
    assert_eq "main" "$(cat "$tmp/config/.update_branch")" \
        "a rejected branch must not touch the tracked channel"
}

test_update_state_read_branch_defaults_to_main() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config"

    assert_eq "main" "$(update_state_read_branch "$tmp/config")" "no state file means main"

    printf 'feature/foo\n' > "$tmp/config/.update_branch"
    assert_eq "main" "$(update_state_read_branch "$tmp/config")" "an unknown channel reads as main"

    printf 'dev\n' > "$tmp/config/.update_branch"
    assert_eq "dev" "$(update_state_read_branch "$tmp/config")" "a recorded channel reads back"
}

test_update_state_read_commit_is_empty_without_a_recording() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/config"

    assert_eq "" "$(update_state_read_commit "$tmp/config")" "no recording means no commit"

    printf 'abc1234\n' > "$tmp/config/.current_commit"
    assert_eq "abc1234" "$(update_state_read_commit "$tmp/config")" "the recording reads back"
}

test_record_installed_revision_keeps_the_channel_on_a_feature_branch() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    mkdir -p "$tmp/config"
    printf 'dev\n' > "$tmp/config/.update_branch"

    git -C "$tmp/repo" checkout -q -b feature/local
    record_installed_revision "$tmp/repo" "$tmp/config"
    status=$?

    assert_status 0 "$status" "recording on a feature branch still records the revision"
    assert_eq "dev" "$(cat "$tmp/config/.update_branch")" \
        "a feature checkout must not re-point the tracked update channel"
}

test_update_state_records_deferral_seen_and_highest() {
    local tmp dir
    tmp="$(new_tmpdir)"
    dir="$tmp/state"

    update_state_set_deferral "$dir" "v2.9.0" "1700000000" "later"
    assert_eq "v2.9.0|1700000000|later" "$(update_state_read_deferral "$dir")" \
        "the deferral names the target it is about"
    update_state_remove "$dir" deferral
    assert_eq "" "$(update_state_read_deferral "$dir")" "a cleared deferral is gone"

    update_state_mark_seen "$dir" "v2.9.0" "1700000001"
    update_state_mark_seen "$dir" "v2.9.0" "1800000000"
    assert_eq "v2.9.0|1700000001" "$(update_state_read_seen "$dir")" \
        "the first sighting is what staleness counts from"

    update_state_mark_highest "$dir" "v2.9.0" "1700000000" "1700000001"
    update_state_mark_highest "$dir" "v2.8.0" "1600000000" "1700000002"
    assert_eq "v2.9.0|1700000000|1700000001" "$(update_state_read_highest "$dir")" \
        "an older release must not lower what has been seen"
    update_state_mark_highest "$dir" "v3.0.0" "1800000000" "1700000003"
    assert_eq "v3.0.0|1800000000|1700000003" "$(update_state_read_highest "$dir")" \
        "a newer release raises it"
}

test_update_state_keeps_a_rollback_point_and_verify_result() {
    local tmp dir
    tmp="$(new_tmpdir)"
    dir="$tmp/state"

    update_state_set_rollback_point "$dir" "abc1234" "2.8.0" "1700000000"
    assert_eq "abc1234|2.8.0|1700000000" "$(update_state_read_rollback_point "$dir")" \
        "the rollback point names what to return to"
    update_state_clear_rollback_point "$dir"
    assert_eq "" "$(update_state_read_rollback_point "$dir")" "a used rollback point is cleared"

    update_state_write_verify "$dir" "failed" "provenance" "1700000001"
    assert_eq "failed|provenance|1700000001" "$(update_state_read_verify "$dir")" \
        "the self-check records which check failed"
}

test_update_state_appends_the_update_log() {
    local tmp dir
    tmp="$(new_tmpdir)"
    dir="$tmp/state"

    update_state_append_log "$dir" "one"
    update_state_append_log "$dir" "two"
    update_state_append_log "$dir" "three"
    assert_eq "three" "$(update_state_read_log "$dir" 1)" "the newest entry comes last"
    assert_eq "one
two
three" "$(update_state_read_log "$dir" 10)" "the log is append only"
}

test_update_state_names_a_run_the_way_the_page_reads_it() {
    local tmp dir line
    tmp="$(new_tmpdir)"
    dir="$tmp/state"

    update_state_write_record "$dir" last-update ok "abc1234" 0 1
    line="$(update_state_read_line "$dir" last-update)"
    assert_eq "ok|abc1234|0|1" "$(printf '%s' "$line" | cut -d'|' -f1-4)" \
        "the outcome record is the one line the shell splits"
    [[ "$(printf '%s' "$line" | cut -d'|' -f5)" =~ ^[0-9]+$ ]] \
        || fail "the outcome record carries the time it was written"

    update_state_log_run "$dir" "aaa1111" "bbb2222" "dev" "ok" "12"
    line="$(update_state_read_log "$dir" 1)"
    assert_eq "6" "$(printf '%s' "$line" | awk -F'|' '{ print NF }')" \
        "the logged run has the six fields the page reads, no more"
    assert_eq "aaa1111|bbb2222|dev|ok|12" "$(printf '%s' "$line" | cut -d'|' -f2-)" \
        "from, to, channel, result and duration in that order"

    update_state_write_progress "$dir" "3" "6" "Deploying configuration files"
    assert_eq "3|6|Deploying configuration files" "$(cut -d'|' -f1-3 "$dir/progress")" \
        "the stage record is the one the page reads back"

    assert_eq "abc1234" "$(update_state_build_label dev abc1234def5678 main)" \
        "a channel run names the build it landed on"
    assert_eq "main" "$(update_state_build_label main abc1234def5678 main)" \
        "a release run keeps talking in versions"
    assert_eq "main" "$(update_state_build_label dev "" main)" \
        "and a run that knows no revision keeps the channel"
}

test_update_state_dir_follows_the_state_home() {    local tmp previous
    tmp="$(new_tmpdir)"
    previous="${XDG_STATE_HOME:-}"
    XDG_STATE_HOME="$tmp/xdg"
    assert_eq "$tmp/xdg/caelestia" "$(update_state_dir)" "the state directory follows XDG_STATE_HOME"
    XDG_STATE_HOME="$previous"
}

test_record_installed_revision_works_from_a_worktree() {
    require_git || return 0
    local tmp status
    tmp="$(new_tmpdir)"
    make_repo "$tmp/repo" "v9.9.9"
    git -C "$tmp/repo" worktree add -q "$tmp/worktree" -b side

    record_installed_revision "$tmp/worktree" "$tmp/config" dev
    status=$?

    assert_status 0 "$status" "a worktree has a .git file, which is still a checkout"
    assert_eq "$(git -C "$tmp/worktree" rev-parse HEAD)" "$(cat "$tmp/config/.current_commit")" \
        "a worktree install records the revision it built"
}

run_tests
