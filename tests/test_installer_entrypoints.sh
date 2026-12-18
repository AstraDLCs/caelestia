#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETUP="$REPO_ROOT/scripts/setup.sh"

test_setup_help_documents_forwarded_options() {
    local out=""
    out="$(bash "$SETUP" --help 2>&1)"
    assert_status 0 "$?" "setup.sh --help should succeed"
    assert_contains "$out" "Usage: scripts/setup.sh" "help should show usage"
    assert_contains "$out" -- "--dry-run" "help should mention dry-run"
    assert_contains "$out" -- "--demo" "help should mention demo mode"
    assert_contains "$out" -- "--yes" "help should mention --yes"
    assert_contains "$out" -- "--preset" "help should mention presets"
}

test_setup_version_reads_tui_version() {
    local out="" expected=""
    expected="$(tr -d '[:space:]' < "$REPO_ROOT/installer/data/tui.version")"
    out="$(bash "$SETUP" --version 2>&1)"
    assert_status 0 "$?" "setup.sh --version should succeed"
    assert_contains "$out" "tui $expected" "version should include tui.version"
}

test_launcher_uses_exit_codes_not_success_markers() {
    local script=""
    script="$(cat "$SETUP")"
    assert_not_contains "$script" "done (success)" "setup.sh must not grep for a success marker"
    assert_contains "$script" "a step failed" "setup.sh should map exit code 7"
    assert_contains "$script" "administrator authorization failed" "setup.sh should map exit code 4"
    assert_not_contains "$script" "INSTALLER EXITED PREMATURELY" "old marker diagnostic should be gone"
}

test_troubleshooting_documents_installer_contract() {
    local docs=""
    docs="$(cat "$REPO_ROOT/docs/TROUBLESHOOTING.md")"
    assert_contains "$docs" "Installer Exit Codes and Logs" "docs should document exit codes and logs"
    assert_contains "$docs" "--dry-run" "docs should document non-interactive flags"
    assert_contains "$docs" "--demo" "docs should document demo mode"
    assert_contains "$docs" "Ctrl+T" "docs should document TUI mode keys"
    assert_contains "$docs" "pam_fprintd.so" "docs should document privilege routes"
}

test_tui_tests_are_wired() {
    local cmake=""
    cmake="$(cat "$REPO_ROOT/installer/tui/CMakeLists.txt")"
    assert_contains "$cmake" "add_executable(tui-tests" "CMake should build the TUI test binary"
    assert_contains "$cmake" "add_test(NAME tui-tests" "CTest should register tui-tests"
}

run_tests
