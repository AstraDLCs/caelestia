#!/usr/bin/env bash
# suite: fast
#
# The shell's start record decides what the next start does: try again, leave plugins
# out, or go back to the build the updater saved. What is checked here is that state
# machine, driven through the real helper.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/shell/scripts/shell-health.sh"
REPORT="$REPO_ROOT/shell/scripts/crash-report.sh"

# Runs the helper against a throwaway state and config directory. A fresh stub dir is
# placed first on PATH so the journal and the updater can be answered by the test.
run_health() {
    local fixture="$1"
    shift
    CAELESTIA_HEALTH_DIR="$fixture/state" \
        CAELESTIA_SHELL_CONFIG="$fixture/config/shell.qml" \
        CAELESTIA_HEALTH_UNIT="caelestia-shell.service" \
        HOME="$fixture/home" \
        XDG_CONFIG_HOME="$fixture/home/.config" \
        PATH="$fixture/bin:$PATH" \
        bash "$SCRIPT" "$@"
}

new_fixture() {
    local dir
    dir="$(new_tmpdir)"
    mkdir -p "$dir/state" "$dir/config" "$dir/bin" "$dir/runtime" "$dir/home/.config"
    : > "$dir/config/shell.qml"
    printf 'bbbbbbb2222222222\n' > "$dir/config/.current_commit"
    stub_bin "$dir/bin" journalctl 'exit 0'
    printf '%s\n' "$dir"
}

start_fails() { # <fixture> [result] [status]
    local fixture="$1"
    run_health "$fixture" prepare >/dev/null
    SERVICE_RESULT="${2:-exit-code}" EXIT_STATUS="${3:-0}" run_health "$fixture" stop
}

test_a_clean_stop_is_not_a_failure() {
    local fixture
    fixture="$(new_fixture)"
    run_health "$fixture" prepare >/dev/null
    SERVICE_RESULT=success EXIT_STATUS=0 run_health "$fixture" stop

    assert_file_missing "$fixture/state/shell-crash" "a clean stop writes no crash record"
    assert_file_missing "$fixture/state/shell-streak" "and does not count toward the streak"
}

test_a_failed_start_counts_toward_the_streak() {
    local fixture
    fixture="$(new_fixture)"
    start_fails "$fixture"
    assert_eq "1" "$(cat "$fixture/state/shell-streak" | cut -d'|' -f1)" "the first failed start is one"
    start_fails "$fixture"
    assert_eq "2" "$(cat "$fixture/state/shell-streak" | cut -d'|' -f1)" "the second is two"

    assert_file_contains "$fixture/state/shell-crash" 'exit-code' \
        "and the crash record says what kind of exit it was"
}

test_a_crash_after_a_healthy_start_is_not_a_streak() {
    local fixture now
    fixture="$(new_fixture)"
    now="$(date +%s)"
    printf '%s|bbbbbbb\n' "$((now - 3600))" > "$fixture/state/shell-start"
    printf '%s|bbbbbbb\n' "$((now - 120))" > "$fixture/state/shell-healthy"
    SERVICE_RESULT=signal EXIT_STATUS=11 run_health "$fixture" stop

    assert_file_exists "$fixture/state/shell-crash" "the crash is still recorded"
    assert_file_missing "$fixture/state/shell-streak" \
        "but a shell that was healthy and died is restarted, not counted against its plugins"
}

test_a_crash_right_after_the_healthy_mark_counts() {
    local fixture
    fixture="$(new_fixture)"
    run_health "$fixture" prepare >/dev/null
    run_health "$fixture" healthy
    SERVICE_RESULT=signal EXIT_STATUS=11 run_health "$fixture" stop

    assert_file_contains "$fixture/state/shell-streak" '1|' \
        "a start that dies within a minute of becoming healthy is the same broken start"
}

test_the_last_error_line_of_the_run_is_kept() {
    local fixture
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" journalctl "printf '%s\n' ' ERROR: Failed to load configuration' ' ERROR:   caused by @shell.qml[85:5]: Type Foo unavailable'"
    start_fails "$fixture"

    assert_file_contains "$fixture/state/shell-crash" \
        'caused by @shell.qml[85:5]: Type Foo unavailable' \
        "the most specific line of the error chain is the one kept"
}

test_the_last_error_line_drops_terminal_colour_codes() {
    local fixture
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" journalctl "printf '\\033[31m ERROR\\033[0m: Failed to load configuration\\n'"
    start_fails "$fixture"

    assert_file_contains "$fixture/state/shell-crash" \
        '|ERROR: Failed to load configuration' \
        "the recorded error reads as plain text"
    assert_file_not_contains "$fixture/state/shell-crash" $'\033' \
        "terminal escape codes are not kept"
}

test_three_failed_starts_switch_to_safe_mode() {
    local fixture mode
    fixture="$(new_fixture)"
    start_fails "$fixture"
    start_fails "$fixture"
    start_fails "$fixture"

    mode="$(run_health "$fixture" prepare)"
    assert_eq "safe" "$mode" "the fourth start leaves plugins out"
    assert_file_exists "$fixture/state/safe-mode" "the flag the wrapper exports is written"
    assert_file_contains "$fixture/state/shell-recovery" 'safe-mode' \
        "and the shell is told what happened, for the recovery notice"
    assert_eq "safe" "$(run_health "$fixture" prepare)" \
        "safe mode stays on for the next start too"
}

test_turning_safe_mode_off_tries_the_plugins_again() {
    local fixture
    fixture="$(new_fixture)"
    start_fails "$fixture"
    start_fails "$fixture"
    start_fails "$fixture"
    run_health "$fixture" prepare >/dev/null

    run_health "$fixture" safe-mode off
    assert_file_missing "$fixture/state/safe-mode" "off clears the flag"
    assert_file_missing "$fixture/state/shell-streak" "and starts the count again"
    assert_eq "normal" "$(run_health "$fixture" prepare)" "the next start is a normal one"
}

test_a_healthy_start_clears_the_streak_and_the_rollback_point() {
    local fixture
    fixture="$(new_fixture)"
    start_fails "$fixture"
    start_fails "$fixture"
    printf 'aaaaaaa111|2.8.0|1700000000\n' > "$fixture/state/rollback-point"

    run_health "$fixture" healthy
    assert_file_missing "$fixture/state/shell-streak" "a working shell clears the streak"
    assert_file_missing "$fixture/state/rollback-point" \
        "and the build that went back is not kept as a rollback target forever"
    assert_file_contains "$fixture/state/shell-healthy" 'bbbbbbb' "the healthy mark names the build"
}

test_safe_mode_still_failing_rolls_back_once() {
    local fixture
    fixture="$(new_fixture)"
    : > "$fixture/state/safe-mode"
    printf '6|100\n' > "$fixture/state/shell-streak"
    printf 'aaaaaaa111|2.8.0|1700000000\n' > "$fixture/state/rollback-point"
    recording_stub "$fixture/bin" caelestia-update "$fixture/calls.log" 0

    assert_eq "normal" "$(run_health "$fixture" prepare)" \
        "after a rollback the next start is a normal one"
    assert_eq "--rollback" "$(calls_to "$fixture/calls.log" caelestia-update)" \
        "the updater was asked for the rollback"
    assert_file_missing "$fixture/state/safe-mode" "safe mode is lifted once the build went back"
    assert_file_contains "$fixture/state/shell-recovery" 'rolled-back|aaaaaaa' \
        "the shell is told which build it is running again"
    assert_file_exists "$fixture/state/rollback-attempted" "the one rollback for this streak is marked used"
}

test_a_failed_rollback_is_not_tried_again() {
    local fixture
    fixture="$(new_fixture)"
    : > "$fixture/state/safe-mode"
    printf '6|100\n' > "$fixture/state/shell-streak"
    printf 'aaaaaaa111|2.8.0|1700000000\n' > "$fixture/state/rollback-point"
    recording_stub "$fixture/bin" caelestia-update "$fixture/calls.log" 1

    assert_eq "safe" "$(run_health "$fixture" prepare)" "a rollback that failed leaves safe mode on"
    run_health "$fixture" prepare >/dev/null
    assert_eq "1" "$(grep -c '^caelestia-update' "$fixture/calls.log")" \
        "and the same rollback is not tried again for this streak"
}

test_there_is_no_rollback_to_the_build_that_is_running() {
    local fixture
    fixture="$(new_fixture)"
    : > "$fixture/state/safe-mode"
    printf '6|100\n' > "$fixture/state/shell-streak"
    printf 'bbbbbbb2222222222|2.8.0|1700000000\n' > "$fixture/state/rollback-point"
    recording_stub "$fixture/bin" caelestia-update "$fixture/calls.log" 0

    assert_eq "safe" "$(run_health "$fixture" prepare)" "a point naming the running build changes nothing"
    assert_file_missing "$fixture/calls.log" "the updater is not called"
}

test_the_recovery_notice_can_be_acknowledged() {
    local fixture
    fixture="$(new_fixture)"
    start_fails "$fixture"
    start_fails "$fixture"
    start_fails "$fixture"
    run_health "$fixture" prepare >/dev/null

    run_health "$fixture" ack
    local line
    line="$(cat "$fixture/state/shell-recovery")"
    assert_contains "$line" 'safe-mode' "the record still says what happened"
    assert_eq "1" "${line##*|}" "and acknowledging marks it read"
}

test_clearing_the_record_leaves_safe_mode_alone() {
    local fixture
    fixture="$(new_fixture)"
    start_fails "$fixture"
    run_health "$fixture" safe-mode on
    printf '%s|bbbbbbb\n' "$(date +%s)" > "$fixture/state/shell-healthy"
    : > "$fixture/state/rollback-attempted"

    run_health "$fixture" clear
    assert_file_missing "$fixture/state/shell-crash" "the record is cleared"
    assert_file_exists "$fixture/state/safe-mode" "but clearing the record does not turn plugins back on"
    assert_file_exists "$fixture/state/shell-healthy" \
        "the healthy mark is a fact about the last working start, not a record to hide"
    assert_file_exists "$fixture/state/rollback-attempted" \
        "and the rollback already spent stays spent"
}

test_the_build_is_read_where_the_updater_records_it() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/quickshell/caelestia"
    printf 'ccccccc3333333333\n' > "$fixture/home/.config/quickshell/caelestia/.current_commit"

    out="$(run_health "$fixture" status)"
    assert_contains "$out" 'build:       ccccccc' \
        "the recorded revision is reported even when the shell config lives elsewhere"
}

test_a_bad_command_says_how_to_use_it() {
    local fixture status
    fixture="$(new_fixture)"
    run_health "$fixture" nonsense >/dev/null 2>&1
    status=$?
    assert_eq "2" "$status" "an unknown command is refused"
}

test_the_crash_folders_are_listed_newest_first() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/crashes/older" "$fixture/crashes/newer"
    touch -d '2026-01-01 00:00:00' "$fixture/crashes/older"
    touch -d '2026-01-02 00:00:00' "$fixture/crashes/newer"

    out="$(CAELESTIA_CRASHES_DIR="$fixture/crashes" run_health "$fixture" crashes)"
    assert_eq "$fixture/crashes/newer" "$(printf '%s\n' "$out" | head -n 1 | cut -d'|' -f2)" \
        "the newest crash folder comes first, which is the one a notice points at"
    assert_eq "$fixture/crashes/older" "$(printf '%s\n' "$out" | tail -n 1 | cut -d'|' -f2)" \
        "and the older one follows it"
    assert_eq "$(date -d '2026-01-02 00:00:00' +%s)" "$(printf '%s\n' "$out" | head -n 1 | cut -d'|' -f1)" \
        "each folder is stamped with the epoch its report was written"
}

test_a_crash_loop_is_turned_into_safe_mode_once() {
    local fixture first second
    fixture="$(new_fixture)"

    run_health "$fixture" native-loop
    first="$(cat "$fixture/state/shell-recovery")"
    assert_file_exists "$fixture/state/safe-mode" "the crash loop leaves plugins out"
    assert_contains "$first" 'native-crash' "and says what happened"

    sleep 1
    run_health "$fixture" native-loop
    second="$(cat "$fixture/state/shell-recovery")"
    assert_eq "$first" "$second" \
        "entering safe mode again is not a new recovery, so the notice is not shown again"
}

test_status_says_what_happened_in_words() {
    local fixture out
    fixture="$(new_fixture)"
    start_fails "$fixture" signal 11

    out="$(run_health "$fixture" status)"
    assert_contains "$out" 'segmentation fault (SIGSEGV)' "the signal is named, not numbered"
    assert_contains "$out" '1 failed start(s) in a row' "the streak is counted"
    assert_contains "$out" 'plugins:     loaded' "and the plugin state is spelled out"
}

# Runs the report builder against the same throwaway state, with a crash folder the crash
# handler would have written.
run_report() {
    local fixture="$1"
    shift
    CAELESTIA_HEALTH_DIR="$fixture/state" \
        CAELESTIA_SHELL_CONFIG="$fixture/config/shell.qml" \
        CAELESTIA_CRASHES_DIR="$fixture/crashes" \
        CAELESTIA_PLUGINS_DIR="$fixture/plugins" \
        CAELESTIA_HEALTH_UNIT="caelestia-shell.service" \
        HOME="$fixture/home" \
        XDG_CONFIG_HOME="$fixture/home/.config" \
        PATH="$fixture/bin:$PATH" \
        bash "$REPORT" "$@"
}

test_the_report_says_what_happened_and_carries_the_trace() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/crashes/run-1" "$fixture/plugins/snowfall"
    printf 'Thread 1 received signal 11\n#0 0x00007f in QQuickItem::polish\n' > "$fixture/crashes/run-1/report.txt"
    printf '2.8.0\n' > "$fixture/config/.current_version"
    start_fails "$fixture" signal 11

    out="$(run_report "$fixture")"
    assert_contains "$out" '- Version: v2.8.0 (bbbbbbb)' "the build is named"
    assert_contains "$out" 'Last crash: segmentation fault (SIGSEGV)' "the crash is in words"
    assert_contains "$out" '#0 0x00007f in QQuickItem::polish' "the stack trace comes with it"
    assert_contains "$out" '1 installed' "and how many plugins were installed"
    assert_contains "$out" '```' "in a pasteable block"
}

run_tests
