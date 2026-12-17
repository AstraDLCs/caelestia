#!/usr/bin/env bash
# suite: fast
#
# The doctor reads shell-owned state and reports what is wrong; fixes are an explicit
# allowlist of shell-owned actions. These tests drive the real script against a throwaway
# HOME, state directory, PATH and /proc root so every check and fix is deterministic.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCTOR="$REPO_ROOT/shell/scripts/shell-doctor.py"
HEALTH_HELPER="$REPO_ROOT/shell/scripts/shell-health.sh"
REPORT="$REPO_ROOT/shell/scripts/crash-report.sh"
PYTHON="$(command -v "${CAELESTIA_TEST_PYTHON:-python3}" 2>/dev/null || true)"

if [[ -z "$PYTHON" ]]; then
    echo "python3 is required to run the doctor tests" >&2
    exit 1
fi

BASH_BIN="$(command -v bash)"

new_fixture() {
    local dir
    dir="$(new_tmpdir)"
    mkdir -p \
        "$dir/home/.config/quickshell/caelestia" \
        "$dir/config/scripts" \
        "$dir/state" \
        "$dir/bin" \
        "$dir/runtime" \
        "$dir/crashes" \
        "$dir/plugins" \
        "$dir/data" \
        "$dir/proc/sys/fs/inotify" \
        "$dir/qml"
    chmod 700 "$dir/runtime"
    : > "$dir/config/shell.qml"
    printf 'ID=arch\n' > "$dir/os-release"
    printf '524288\n' > "$dir/proc/sys/fs/inotify/max_user_watches"
    ln -s "$BASH_BIN" "$dir/bin/bash"
    local tool tool_path
    for tool in rm mv grep cat head tail cut tr uname dirname find sort sleep date id stat mkdir chmod ln; do
        tool_path="$(command -v "$tool" 2>/dev/null || true)"
        [[ -n "$tool_path" ]] && ln -s "$tool_path" "$dir/bin/$tool"
    done
    printf '%s\n' "$dir"
}

run_doctor() {
    local fixture="$1"
    shift
    env \
        CAELESTIA_HEALTH_DIR="${CAELESTIA_HEALTH_DIR-$fixture/state}" \
        CAELESTIA_SHELL_CONFIG="${CAELESTIA_SHELL_CONFIG-$fixture/config/shell.qml}" \
        CAELESTIA_SHELL_HEALTH="${CAELESTIA_SHELL_HEALTH-$HEALTH_HELPER}" \
        CAELESTIA_CRASHES_DIR="${CAELESTIA_CRASHES_DIR-$fixture/crashes}" \
        CAELESTIA_PLUGINS_DIR="${CAELESTIA_PLUGINS_DIR-$fixture/plugins}" \
        CAELESTIA_DATA_DIR="${CAELESTIA_DATA_DIR-$fixture/data}" \
        CAELESTIA_LIB_DIR="${CAELESTIA_LIB_DIR-$fixture/lib}" \
        CAELESTIA_DOCTOR_OS_RELEASE="${CAELESTIA_DOCTOR_OS_RELEASE-$fixture/os-release}" \
        CAELESTIA_DOCTOR_PROC_ROOT="${CAELESTIA_DOCTOR_PROC_ROOT-$fixture/proc}" \
        CAELESTIA_DOCTOR_SHELL_PID="${CAELESTIA_DOCTOR_SHELL_PID-}" \
        CAELESTIA_DOCTOR_AUTOFIX="${CAELESTIA_DOCTOR_AUTOFIX-1}" \
        HOME="$fixture/home" \
        XDG_CONFIG_HOME="$fixture/home/.config" \
        XDG_STATE_HOME="$fixture/home/.local/state" \
        XDG_CACHE_HOME="$fixture/home/.cache" \
        XDG_DATA_HOME="$fixture/home/.local/share" \
        XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR-$fixture/runtime}" \
        QML2_IMPORT_PATH="${QML2_IMPORT_PATH-$fixture/qml}" \
        PATH="${DOCTOR_PATH-$fixture/bin}" \
        "$PYTHON" "$DOCTOR" "$@"
}

json_assert() {
    local file="$1" expression="$2"
    "$PYTHON" -c '
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    d = json.load(handle)
assert eval(sys.argv[2]), sys.argv[2]
print("ok")
' "$file" "$expression" 2>&1
}

assert_json() {
    local message="$1" file="$2" expression="$3" out
    out="$(json_assert "$file" "$expression")"
    [[ "$out" == "ok" ]] || fail_with_output "$message" "$out"
}

check_status() {
    "$PYTHON" -c '
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    d = json.load(handle)
matches = [check for check in d["checks"] if check["id"] == sys.argv[2]]
print(matches[0]["status"] if matches else "MISSING")
' "$1" "$2"
}

check_field() {
    "$PYTHON" -c '
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    d = json.load(handle)
matches = [check for check in d["checks"] if check["id"] == sys.argv[2]]
if not matches:
    print("MISSING")
else:
    value = matches[0].get(sys.argv[3])
    if value is True:
        print("true")
    elif value is False:
        print("false")
    elif isinstance(value, (dict, list)):
        print(json.dumps(value))
    else:
        print("" if value is None else value)
' "$1" "$2" "$3"
}

snapshot() {
    find "$1" -printf '%P|%y|%s|%T@\n' 2>/dev/null | sort
}

# A systemctl stub whose shell unit starts failed and becomes healthy after reset-failed.
write_stateful_systemctl() {
    local fixture="$1"
    stub_bin "$fixture/bin" systemctl '
printf "%s\n" "$*" >> "$SYSTEMCTL_LOG"
case "$*" in
    *"show caelestia-shell.service"*)
        if [ -f "$SYSTEMCTL_STATE/failed" ]; then
            printf "LoadState=loaded\nUnitFileState=enabled\nActiveState=failed\nSubState=failed\nResult=exit-code\n"
        else
            printf "LoadState=loaded\nUnitFileState=enabled\nActiveState=active\nSubState=running\nResult=success\n"
        fi
        ;;
    *"reset-failed caelestia-shell.service"*)
        rm -f "$SYSTEMCTL_STATE/failed"
        ;;
esac
exit 0'
}

test_list_names_every_check() {
    local fixture out
    fixture="$(new_fixture)"
    out="$(run_doctor "$fixture" --list)"
    assert_contains "$out" "startup.unit" "startup checks are listed"
    assert_contains "$out" "install.verify" "install checks are listed"
    assert_contains "$out" "plugins.load-errors" "plugin checks are listed"
    assert_contains "$out" "resources.state-dir" "resource checks are listed"
    assert_contains "$out" "fix: auto" "fix kinds are shown"
}

test_a_scan_is_read_only() {
    local fixture before after
    fixture="$(new_fixture)"
    mkdir -p "$fixture/plugins/bad" "$fixture/home/.config/caelestia"
    printf '{not json\n' > "$fixture/plugins/bad/metadata.json"
    printf '{ "bar": { "statusIcons": true } }\n' > "$fixture/home/.config/caelestia/shell.json"
    printf '2|1700000000\n' > "$fixture/state/shell-streak"
    printf '1700000000|exit-code|1|boom\n' > "$fixture/state/shell-crash"

    before="$(snapshot "$fixture")"
    run_doctor "$fixture" --json >/dev/null 2>&1
    after="$(snapshot "$fixture")"
    assert_eq "$before" "$after" "a scan changes nothing under the fixture"
}

test_the_json_report_is_pure_and_complete() {
    local fixture out status
    fixture="$(new_fixture)"
    out="$(mktemp)"
    run_doctor "$fixture" --json >"$out" 2>"$out.err"
    status=$?
    assert_eq "" "$(cat "$out.err")" "a scan writes no diagnostics to stderr"
    assert_json "the report has the schema version" "$out" 'd["schema"] == 1'
    assert_json "the summary counts every check" "$out" \
        'sum(d["summary"][key] for key in ("ok", "info", "warning", "error", "skipped")) == len(d["checks"])'
    assert_json "every check has the documented fields" "$out" \
        'all(set(("id", "category", "title", "status", "detail", "evidence", "blockedBy", "fix", "fixed", "docs")) <= set(c) for c in d["checks"])'
    assert_json "check ids are unique" "$out" 'len({c["id"] for c in d["checks"]}) == len(d["checks"])'
    assert_eq "0" "$([[ $status -eq 0 || $status -eq 1 ]] && echo 0 || echo 1)" \
        "the scan exits 0 or 1, never a crash"
    rm -f "$out" "$out.err"
}

test_warnings_only_fail_under_strict() {
    local fixture out status
    fixture="$(new_fixture)"
    printf '' > "$fixture/state/safe-mode"
    printf 'safe-mode||1700000000|0\n' > "$fixture/state/shell-recovery"
    out="$(mktemp)"

    run_doctor "$fixture" startup.safe-mode --json >"$out" 2>/dev/null
    status=$?
    assert_eq "warning" "$(check_status "$out" startup.safe-mode)" "safe mode is a warning"
    assert_eq "0" "$status" "warnings alone exit 0"

    run_doctor "$fixture" startup.safe-mode --strict --json >"$out" 2>/dev/null
    status=$?
    assert_eq "1" "$status" "--strict makes warnings fail"
    rm -f "$out"
}

test_an_unknown_check_or_fix_is_refused() {
    local fixture status
    fixture="$(new_fixture)"
    run_doctor "$fixture" nonsense >/dev/null 2>&1
    assert_eq "2" "$?" "an unknown check is a usage error"
    run_doctor "$fixture" --fix nonsense >/dev/null 2>&1
    status=$?
    assert_eq "2" "$status" "an unknown fix id is a usage error"
}

test_a_failed_unit_is_auto_reset() {
    local fixture out log
    fixture="$(new_fixture)"
    log="$fixture/systemctl.log"
    mkdir -p "$fixture/systemd-state"
    : > "$fixture/systemd-state/failed"
    write_stateful_systemctl "$fixture"
    out="$(mktemp)"

    SYSTEMCTL_LOG="$log" SYSTEMCTL_STATE="$fixture/systemd-state" \
        run_doctor "$fixture" startup.unit --auto-fix --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the auto-fix resolves the warning"
    assert_eq "ok" "$(check_status "$out" startup.unit)" "the failed unit was reset"
    assert_eq "true" "$(check_field "$out" startup.unit fixed)" "the result records the fix"
    assert_file_contains "$log" "reset-failed caelestia-shell.service" "reset-failed was run"
    assert_file_missing "$fixture/systemd-state/failed" "the failed state is gone"

    : > "$log"
    SYSTEMCTL_LOG="$log" SYSTEMCTL_STATE="$fixture/systemd-state" \
        run_doctor "$fixture" startup.unit --fix startup.unit --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "fixing an already healthy check succeeds"
    assert_file_not_contains "$log" "reset-failed" "no reset is issued for an already healthy check"
    rm -f "$out"
}

test_clearing_the_record_is_explicit_and_leaves_safe_mode() {
    local fixture out
    fixture="$(new_fixture)"
    printf '3|1700000000\n' > "$fixture/state/shell-streak"
    : > "$fixture/state/safe-mode"
    out="$(mktemp)"

    run_doctor "$fixture" startup.ledger-failed-starts --fix startup.ledger-failed-starts --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the explicit fix succeeds"
    assert_eq "ok" "$(check_status "$out" startup.ledger-failed-starts)" "the record is cleared"
    assert_file_missing "$fixture/state/shell-streak" "the streak file is gone"
    assert_file_exists "$fixture/state/safe-mode" "clearing the record leaves safe mode alone"
    rm -f "$out"
}

test_turning_safe_mode_off_runs_the_helper_and_restarts() {
    local fixture out log
    fixture="$(new_fixture)"
    log="$fixture/systemctl.log"
    mkdir -p "$fixture/systemd-state"
    write_stateful_systemctl "$fixture"
    : > "$fixture/state/safe-mode"
    printf 'safe-mode||1700000000|0\n' > "$fixture/state/shell-recovery"
    out="$(mktemp)"

    SYSTEMCTL_LOG="$log" SYSTEMCTL_STATE="$fixture/systemd-state" \
        run_doctor "$fixture" startup.safe-mode --fix startup.safe-mode --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the explicit fix exits 0"
    assert_eq "ok" "$(check_status "$out" startup.safe-mode)" "safe mode is off"
    assert_file_missing "$fixture/state/safe-mode" "the flag is gone"
    assert_file_contains "$log" "restart caelestia-shell.service" "the shell is restarted"
    rm -f "$out"
}

test_a_manual_fix_is_never_executed() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/plugins/broken"
    printf '{broken\n' > "$fixture/plugins/broken/metadata.json"
    out="$(mktemp)"

    run_doctor "$fixture" plugins.manifests --fix plugins.manifests --json >"$out" 2>"$out.err"
    assert_eq "1" "$?" "an unresolvable manual fix exits 1"
    assert_eq "warning" "$(check_status "$out" plugins.manifests)" "the finding stays"
    assert_eq "false" "$(check_field "$out" plugins.manifests fixed)" "nothing was marked fixed"
    assert_file_contains "$fixture/plugins/broken/metadata.json" "{broken" "the plugin file is untouched"
    assert_contains "$(cat "$out.err")" "manual fix" "the refusal names the manual fix"
    rm -f "$out" "$out.err"
}

test_config_parse_blocks_live_diagnostics() {
    local fixture live out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/caelestia"
    printf '{ "bar": \n' > "$fixture/home/.config/caelestia/shell.json"
    live="$fixture/live.json"
    printf '{"schema":1,"configDiagnostics":[{"option":"bar.x","message":"bad"}]}\n' > "$live"
    out="$(mktemp)"

    run_doctor "$fixture" config.parse config.live-diagnostics --live "$live" --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" config.parse)" "broken JSON is an error"
    assert_eq "skipped" "$(check_status "$out" config.live-diagnostics)" "the dependent check is skipped"
    assert_eq '["config.parse"]' "$(check_field "$out" config.live-diagnostics blockedBy)" \
        "and names its blocker"
    rm -f "$out"
}

test_missing_qml_libraries_block_plugin_errors() {
    local fixture live out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/qml/Caelestia/Config"
    : > "$fixture/qml/Caelestia/Config/libcaelestia-test.so"
    stub_bin "$fixture/bin" ldd "echo 'libfoo.so.1 => not found'"
    live="$fixture/live.json"
    printf '{"schema":1,"pluginLoadErrors":{"bad":"compile error"}}\n' > "$live"
    out="$(mktemp)"

    run_doctor "$fixture" install.qml-libraries plugins.load-errors --live "$live" --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" install.qml-libraries)" "the unresolved library is an error"
    assert_eq "skipped" "$(check_status "$out" plugins.load-errors)" "plugin errors are a symptom"
    assert_eq '["install.qml-libraries"]' "$(check_field "$out" plugins.load-errors blockedBy)" \
        "the root cause is named"
    rm -f "$out"
}

test_disabling_a_failed_plugin_uses_the_shell_ipc() {
    local fixture live out log
    fixture="$(new_fixture)"
    live="$fixture/live.json"
    log="$fixture/ipc.log"
    printf '{"schema":1,"pluginLoadErrors":{"bad":"compile error"}}\n' > "$live"
    # stub_bin writes the body, and the fixture PATH intentionally has only the binaries we list.
    stub_bin "$fixture/bin" caelestia-shell-ipc '
printf "%s\n" "$*" >> "$IPC_LOG"
printf "{\"schema\":1,\"pluginLoadErrors\":{}}\n" > "$LIVE_FILE"
exit 0'
    out="$(mktemp)"

    IPC_LOG="$log" LIVE_FILE="$live" \
        run_doctor "$fixture" plugins.load-errors --live "$live" --fix plugins.load-errors --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the shell fix succeeds"
    assert_eq "ok" "$(check_status "$out" plugins.load-errors)" "the check is re-run and passes"
    assert_eq "true" "$(check_field "$out" plugins.load-errors fixed)" "the fix is recorded"
    assert_file_contains "$log" "call shellHealth disablePlugin bad" "the plugin is disabled through IPC"
    rm -f "$out"
}

test_shell_fixes_reread_live_facts_from_the_shell() {
    local fixture live out log
    fixture="$(new_fixture)"
    live="$fixture/state/doctor-live.json"
    log="$fixture/ipc.log"
    printf '{"schema":1,"pluginLoadErrors":{"bad":"compile error"}}\n' > "$live"
    stub_bin "$fixture/bin" caelestia-shell-ipc '
printf "%s\n" "$*" >> "$IPC_LOG"
printf "{\"schema\":1,\"pluginLoadErrors\":{}}\n" > "$LIVE_FILE"
exit 0'
    out="$(mktemp)"

    CAELESTIA_DOCTOR_SHELL_PID=4242 \
    CAELESTIA_DOCTOR_LIVE='{"schema":1,"pluginLoadErrors":{"bad":"compile error"}}' \
    IPC_LOG="$log" LIVE_FILE="$live" \
        run_doctor "$fixture" plugins.load-errors --fix plugins.load-errors --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the shell fix succeeds"
    assert_eq "ok" "$(check_status "$out" plugins.load-errors)" "the re-check reads the updated live facts"
    assert_eq "true" "$(check_field "$out" plugins.load-errors fixed)" "the fix is recorded"
    assert_file_contains "$log" "call shellHealth disablePlugin bad" "the plugin is disabled through IPC"
    rm -f "$out"
}

test_auto_fix_creates_the_state_directory_and_touches_nothing_else() {
    local fixture out
    fixture="$(new_fixture)"
    rm -rf "$fixture/state"
    mkdir -p "$fixture/plugins/broken" "$fixture/home/.config/caelestia"
    printf '{broken\n' > "$fixture/plugins/broken/metadata.json"
    printf '{bad\n' > "$fixture/home/.config/caelestia/shell.json"
    out="$(mktemp)"

    run_doctor "$fixture" resources.state-dir --auto-fix --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the auto-fix resolves the warning"
    assert_eq "ok" "$(check_status "$out" resources.state-dir)" "the state directory now exists"
    assert_eq "true" "$(check_field "$out" resources.state-dir fixed)" "the fix is recorded"
    assert_is_dir "$fixture/state" "the state directory was created"
    assert_eq "700" "$(stat -c %a "$fixture/state")" "it is private to the user"
    assert_file_contains "$fixture/plugins/broken/metadata.json" "{broken" "plugins are untouched"
    assert_file_contains "$fixture/home/.config/caelestia/shell.json" "{bad" "the user config is untouched"
    rm -f "$out"
}

test_auto_fix_dry_run_changes_nothing() {
    local fixture out
    fixture="$(new_fixture)"
    rm -rf "$fixture/state"
    out="$(mktemp)"

    run_doctor "$fixture" resources.state-dir --auto-fix --dry-run --json >"$out" 2>/dev/null
    assert_file_missing "$fixture/state" "dry-run does not create the state directory"
    assert_json "dry-run is recorded" "$out" 'd.get("dryRun") is True'
    assert_json "the would-be action is listed" "$out" \
        'any(action.get("dryRun") and action["id"] == "resources.state-dir" for action in d.get("actions", []))'
    rm -f "$out"
}

test_auto_fix_obeys_the_opt_out_and_safe_mode() {
    local fixture out
    fixture="$(new_fixture)"
    rm -rf "$fixture/state"
    out="$(mktemp)"

    CAELESTIA_DOCTOR_AUTOFIX=0 \
        run_doctor "$fixture" resources.state-dir --auto-fix --json >"$out" 2>/dev/null
    assert_file_missing "$fixture/state" "the opt-out prevents auto-fix"
    assert_json "the opt-out is explained" "$out" 'any("disabled" in note for note in d.get("notes", []))'

    fixture="$(new_fixture)"
    : > "$fixture/state/safe-mode"
    XDG_RUNTIME_DIR='' \
        run_doctor "$fixture" env.runtime-dir --auto-fix --json >"$out" 2>/dev/null
    assert_file_missing "$fixture/state/run" "safe mode skips auto-fix"
    assert_json "safe mode is named" "$out" 'any("safe mode" in note for note in d.get("notes", []))'
    rm -f "$out"
}

test_runtime_fallback_is_created_and_rechecked() {
    local fixture out
    fixture="$(new_fixture)"
    out="$(mktemp)"
    XDG_RUNTIME_DIR='' \
        run_doctor "$fixture" env.runtime-dir --auto-fix --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the auto-fix succeeds"
    assert_eq "ok" "$(check_status "$out" env.runtime-dir)" "the fallback satisfies the check"
    assert_eq "true" "$(check_field "$out" env.runtime-dir fixed)" "the fix is recorded"
    assert_eq "700" "$(stat -c %a "$fixture/state/run")" "the fallback is private"
    rm -f "$out"
}

test_legacy_safe_mode_variable_is_unset() {
    local fixture out log envfile
    fixture="$(new_fixture)"
    log="$fixture/systemctl.log"
    envfile="$fixture/user-manager.env"
    printf 'CAELESTIA_SAFE_MODE=1\nLANG=C\n' > "$envfile"
    stub_bin "$fixture/bin" systemctl '
printf "%s\n" "$*" >> "$SYSTEMCTL_LOG"
case "$*" in
    *"show-environment"*) cat "$SYSTEMCTL_ENV" ;;
    *"unset-environment CAELESTIA_SAFE_MODE"*)
        grep -v "^CAELESTIA_SAFE_MODE=" "$SYSTEMCTL_ENV" > "$SYSTEMCTL_ENV.tmp"
        mv "$SYSTEMCTL_ENV.tmp" "$SYSTEMCTL_ENV"
        ;;
esac
exit 0'
    out="$(mktemp)"

    SYSTEMCTL_LOG="$log" SYSTEMCTL_ENV="$envfile" \
        run_doctor "$fixture" env.legacy-safe-mode --auto-fix --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the auto-fix succeeds"
    assert_eq "ok" "$(check_status "$out" env.legacy-safe-mode)" "the variable is gone"
    assert_eq "true" "$(check_field "$out" env.legacy-safe-mode fixed)" "the fix is recorded"
    assert_file_not_contains "$envfile" "CAELESTIA_SAFE_MODE" "the user manager env is clean"
    assert_file_contains "$log" "unset-environment CAELESTIA_SAFE_MODE" "the unsets are issued"
    rm -f "$out"
}

test_mangohud_injection_is_an_error_until_the_unit_guards_it() {
    local fixture out unit
    fixture="$(new_fixture)"
    mkdir -p "$fixture/proc/4242" "$fixture/home/.config/systemd/user"
    printf '%s\0' 'MANGOHUD=1' 'PATH=/usr/bin' > "$fixture/proc/4242/environ"
    unit="$fixture/home/.config/systemd/user/caelestia-shell.service"
    printf '[Service]\nExecStart=/bin/true\n' > "$unit"
    out="$(mktemp)"

    CAELESTIA_DOCTOR_SHELL_PID=4242 \
        run_doctor "$fixture" env.mangohud --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" env.mangohud)" "injected MangoHud is an error"

    printf '[Service]\nEnvironment=DISABLE_MANGOHUD=1\nExecStart=/bin/true\n' > "$unit"
    printf '%s\0' 'DISABLE_MANGOHUD=1' 'PATH=/usr/bin' > "$fixture/proc/4242/environ"
    CAELESTIA_DOCTOR_SHELL_PID=4242 \
        run_doctor "$fixture" env.mangohud --json >"$out" 2>/dev/null
    assert_eq "ok" "$(check_status "$out" env.mangohud)" "the unit guard clears the error"
    rm -f "$out"
}

test_install_verify_reports_matching_and_missing_provenance() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/qml/Caelestia/Config" "$fixture/home/.config/quickshell/caelestia"
    : > "$fixture/qml/Caelestia/Config/qmldir"
    : > "$fixture/qml/Caelestia/Config/libcaelestia-test.so"
    printf 'abcdef1234567890\n' > "$fixture/home/.config/quickshell/caelestia/.current_commit"
    printf 'VERSION=2.8.0\n' > "$fixture/home/.config/quickshell/caelestia/.current_version"
    printf '{"source_revision":"abcdef1234567890"}\n' > "$fixture/data/build-provenance.json"
    out="$(mktemp)"

    run_doctor "$fixture" install.verify --json >"$out" 2>/dev/null
    assert_eq "ok" "$(check_status "$out" install.verify)" "a matching install verifies"

    rm -f "$fixture/data/build-provenance.json"
    run_doctor "$fixture" install.verify --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" install.verify)" "missing provenance is an error"
    rm -f "$out"
}

test_mangohud_when_the_shell_is_not_running_uses_the_unit_guard() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/systemd/user"
    printf '[Service]\nEnvironment=DISABLE_MANGOHUD=1\nExecStart=/bin/true\n' \
        > "$fixture/home/.config/systemd/user/caelestia-shell.service"
    out="$(mktemp)"

    MANGOHUD=1 run_doctor "$fixture" env.mangohud --json >"$out" 2>/dev/null
    assert_eq "ok" "$(check_status "$out" env.mangohud)" \
        "a guarded unit is safe even when the terminal has MangoHud set"
    rm -f "$out"
}

test_wayland_without_a_display_socket_is_flagged() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/proc/777"
    printf '%s\0' 'XDG_SESSION_TYPE=wayland' 'XDG_CURRENT_DESKTOP=KDE' > "$fixture/proc/777/environ"
    out="$(mktemp)"

    CAELESTIA_DOCTOR_SHELL_PID=777 \
        run_doctor "$fixture" env.session --json >"$out" 2>/dev/null
    assert_eq "warning" "$(check_status "$out" env.session)" \
        "a Wayland session with no WAYLAND_DISPLAY is flagged"
    rm -f "$out"
}

test_unreadable_service_state_is_skipped() {
    local fixture out
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" systemctl "exit 1"
    stub_bin "$fixture/bin" cliphist "exit 0"
    out="$(mktemp)"

    run_doctor "$fixture" services.cliphist --json >"$out" 2>/dev/null
    assert_eq "skipped" "$(check_status "$out" services.cliphist)" \
        "a failed systemctl query is not mistaken for a missing service"
    rm -f "$out"
}

test_ydotoold_is_informational() {
    local fixture out
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" systemctl '
if [[ "$*" == *"show ydotoold.service"* ]]; then
    printf "LoadState=loaded\nUnitFileState=enabled\nActiveState=inactive\nSubState=dead\nResult=success\nFragmentPath=/tmp/ydotoold.service\n"
    exit 0
fi
exit 1
'
    out="$(mktemp)"

    run_doctor "$fixture" services.ydotoold --json >"$out" 2>/dev/null
    assert_eq "info" "$(check_status "$out" services.ydotoold)" \
        "an inactive ydotoold is informational, not a problem"
    assert_json "the informational check offers no fix" "$out" 'd["checks"][0]["fix"] is None'
    rm -f "$out"
}

test_workspace_tracker_read_failure_is_skipped() {
    local fixture out
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" kreadconfig6 "exit 1"
    stub_bin "$fixture/bin" qdbus6 "exit 0"
    out="$(mktemp)"

    run_doctor "$fixture" kde.workspace-tracker --json >"$out" 2>/dev/null
    assert_eq "skipped" "$(check_status "$out" kde.workspace-tracker)" \
        "a failed kreadconfig6 query is not reported as the effect being disabled"
    rm -f "$out"
}

test_plugin_errors_prefer_a_disableable_plugin() {
    local fixture live out
    fixture="$(new_fixture)"
    live="$fixture/live.json"
    printf '{"schema":1,"pluginLoadErrors":{"/tmp/bad":"invalid manifest","good":"compile error"}}\n' > "$live"
    out="$(mktemp)"

    run_doctor "$fixture" plugins.load-errors --live "$live" --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" plugins.load-errors)" "the failures are still an error"
    assert_json "a disableable plugin is offered for the fix" "$out" \
        'd["checks"][0]["fix"]["kind"] == "explicit" and d["checks"][0]["fix"]["label"] == "Turn off good"'
    rm -f "$out"
}

test_parallel_checks_share_the_shell_process_lookup() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/proc/4242"
    printf '%s\0' "/usr/bin/quickshell" "-n" "-p" "$fixture/config/shell.qml" \
        > "$fixture/proc/4242/cmdline"
    printf '%s\0' \
        "CAELESTIA_SHELL_CONFIG=$fixture/config/shell.qml" \
        "QML2_IMPORT_PATH=$fixture/qml:$fixture/home/.config/quickshell/caelestia" \
        "XDG_SESSION_TYPE=wayland" \
        "WAYLAND_DISPLAY=wayland-1" \
        "XDG_CURRENT_DESKTOP=KDE" \
        > "$fixture/proc/4242/environ"
    stub_bin "$fixture/bin" pgrep '
sleep 0.1
printf "4242\n"
'
    out="$(mktemp)"

    run_doctor "$fixture" install.liveness env.shell-process env.session --json \
        >"$out" 2>/dev/null
    assert_eq "ok" "$(check_status "$out" install.liveness)" \
        "liveness finds the shell"
    assert_eq "ok" "$(check_status "$out" env.shell-process)" \
        "the shell process environment is read"
    assert_eq "ok" "$(check_status "$out" env.session)" \
        "the session check reads the shell environment"
    rm -f "$out"
}

test_shell_process_environment_is_checked() {
    local fixture out envfile
    fixture="$(new_fixture)"
    mkdir -p "$fixture/proc/5151"
    envfile="$fixture/proc/5151/environ"
    import_path="$fixture/home/.local/lib/qt6/qml:$fixture/home/.config/quickshell/caelestia"
    printf '%s\0' \
        "CAELESTIA_SHELL_CONFIG=$fixture/config/shell.qml" \
        "QML2_IMPORT_PATH=$import_path" \
        'QSG_RENDER_LOOP=threaded' > "$envfile"
    out="$(mktemp)"

    CAELESTIA_DOCTOR_SHELL_PID=5151 \
        run_doctor "$fixture" env.shell-process --json >"$out" 2>/dev/null
    assert_eq "ok" "$(check_status "$out" env.shell-process)" "the expected environment passes"

    printf '%s\0' \
        "CAELESTIA_SHELL_CONFIG=$fixture/other/shell.qml" \
        "QML2_IMPORT_PATH=$import_path" > "$envfile"
    CAELESTIA_DOCTOR_SHELL_PID=5151 \
        run_doctor "$fixture" env.shell-process --json >"$out" 2>/dev/null
    assert_eq "warning" "$(check_status "$out" env.shell-process)" "a mismatched config warns"
    rm -f "$out"
}

test_an_unreadable_plugin_manifest_is_reported_not_crashed() {
    if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
        skip_test "permission test needs a non-root user"
        return 0
    fi
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/plugins/bad"
    printf '{"id":"bad","name":"Bad"}\n' > "$fixture/plugins/bad/metadata.json"
    chmod 000 "$fixture/plugins/bad/metadata.json"
    out="$(mktemp)"

    run_doctor "$fixture" plugins.manifests --json >"$out" 2>/dev/null
    assert_eq "warning" "$(check_status "$out" plugins.manifests)" \
        "an unreadable manifest is a warning, not a failed check"
    chmod 600 "$fixture/plugins/bad/metadata.json"
    rm -f "$out"
}

test_runtime_fallback_with_open_permissions_is_restricted() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/state/run"
    chmod 755 "$fixture/state/run"
    out="$(mktemp)"

    XDG_RUNTIME_DIR='' \
        run_doctor "$fixture" env.runtime-dir --auto-fix --json >"$out" 2>/dev/null
    assert_eq "0" "$?" "the auto-fix succeeds"
    assert_eq "ok" "$(check_status "$out" env.runtime-dir)" "the fallback is ready again"
    assert_eq "true" "$(check_field "$out" env.runtime-dir fixed)" "the fix is recorded"
    assert_eq "700" "$(stat -c %a "$fixture/state/run")" "the fallback is restricted to the user"
    rm -f "$out"
}

test_deps_tools_uses_distro_package_hints() {
    local fixture out
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" quickshell "exit 0"
    stub_bin "$fixture/bin" python3 "exit 0"
    out="$(mktemp)"

    run_doctor "$fixture" deps.tools --json >"$out" 2>/dev/null
    assert_eq "warning" "$(check_status "$out" deps.tools)" "optional tools missing is a warning"
    assert_contains "$(check_field "$out" deps.tools fix)" "sudo pacman -S --needed" \
        "the fix names the distro package command"

    rm -f "$fixture/bin/python3"
    run_doctor "$fixture" deps.tools --json >"$out" 2>/dev/null
    assert_eq "error" "$(check_status "$out" deps.tools)" "a missing required tool is an error"
    rm -f "$out"
}

test_deps_fonts_reports_missing_families() {
    local fixture out
    fixture="$(new_fixture)"
    stub_bin "$fixture/bin" fc-match '
case "$3" in
    "Material Symbols Rounded") printf "Material Symbols Rounded" ;;
    *) printf "DejaVu Sans" ;;
esac'
    out="$(mktemp)"

    run_doctor "$fixture" deps.fonts --json >"$out" 2>/dev/null
    assert_eq "warning" "$(check_status "$out" deps.fonts)" "missing fonts are a warning"
    assert_contains "$(check_field "$out" deps.fonts title)" "2 fonts missing" \
        "a matching family counts as present and the others as missing"
    rm -f "$out"
}

test_the_crash_report_includes_a_doctor_summary() {
    local fixture out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/config/scripts"
    cp "$DOCTOR" "$fixture/config/scripts/shell-doctor.py"
    cp -R "$REPO_ROOT/shell/scripts/doctor" "$fixture/config/scripts/doctor"
    ln -s "$PYTHON" "$fixture/bin/python3"
    : > "$fixture/state/safe-mode"
    printf 'safe-mode||1700000000|0\n' > "$fixture/state/shell-recovery"
    out="$(mktemp)"

    env \
        CAELESTIA_HEALTH_DIR="$fixture/state" \
        CAELESTIA_SHELL_CONFIG="$fixture/config/shell.qml" \
        CAELESTIA_SHELL_HEALTH="$HEALTH_HELPER" \
        CAELESTIA_CRASHES_DIR="$fixture/crashes" \
        CAELESTIA_PLUGINS_DIR="$fixture/plugins" \
        CAELESTIA_DATA_DIR="$fixture/data" \
        CAELESTIA_DOCTOR_OS_RELEASE="$fixture/os-release" \
        CAELESTIA_DOCTOR_PROC_ROOT="$fixture/proc" \
        CAELESTIA_DOCTOR_SHELL_PID="" \
        HOME="$fixture/home" \
        XDG_CONFIG_HOME="$fixture/home/.config" \
        XDG_STATE_HOME="$fixture/home/.local/state" \
        XDG_CACHE_HOME="$fixture/home/.cache" \
        XDG_DATA_HOME="$fixture/home/.local/share" \
        XDG_RUNTIME_DIR="$fixture/runtime" \
        QML2_IMPORT_PATH="$fixture/qml" \
        PATH="$fixture/bin" \
        bash "$REPORT" >"$out" 2>/dev/null

    assert_contains "$(cat "$out")" "#### Doctor summary" "the report has a doctor section"
    assert_contains "$(cat "$out")" "startup.safe-mode" "the doctor findings are listed"
    rm -f "$out"
}

test_config_option_removal_backs_up_and_rechecks() {
    local fixture config live out status watcher backup
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/caelestia"
    config="$fixture/home/.config/caelestia/shell.json"
    live="$fixture/state/doctor-live.json"
    cat > "$config" <<'JSON'
{
    "border": {
        "screenRounding": 2,
        "rounding": 8
    },
    "general": {
        "compact": true
    }
}
JSON
    printf '{"schema":1,"configDiagnostics":[{"option":"border.screenRounding","message":"unknown option"}]}\n' > "$live"

    # The shell republishes live facts after its config watcher reloads. Stand in for it so
    # the doctor's recheck sees the changed config instead of the snapshot from before.
    (
        for _ in {1..30}; do
            if ! grep -q "screenRounding" "$config" 2>/dev/null; then
                printf '{"schema":1,"configDiagnostics":[]}\n' > "$live"
                break
            fi
            sleep 0.05
        done
    ) &
    watcher=$!
    out="$(mktemp)"

    run_doctor "$fixture" config.live-diagnostics --live "$live" --fix config.live-diagnostics --json >"$out" 2>/dev/null
    status=$?
    wait "$watcher" 2>/dev/null || true

    assert_eq "0" "$status" "the config fix exits 0"
    assert_eq "ok" "$(check_status "$out" config.live-diagnostics)" "the recheck passes after the option is removed"
    assert_eq "true" "$(check_field "$out" config.live-diagnostics fixed)" "the fix is recorded"
    assert_file_not_contains "$config" "screenRounding" "the invalid option is gone"
    "$PYTHON" -c '
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
assert data["border"]["rounding"] == 8
assert data["general"]["compact"] is True
' "$config" || fail_with_output "other config values are preserved" "config no longer matches"

    backup="$(find "$fixture/home/.config/caelestia" -maxdepth 1 -name 'shell.json.bak-*' -print -quit)"
    assert_file_exists "$backup" "a timestamped backup is written"
    assert_file_contains "$backup" "screenRounding" "the backup keeps the original option"
    assert_json "the report names the backup" "$out" \
        'any("backup" in action["message"] for action in d.get("actions", []))'
    rm -f "$out"
}

test_config_removal_refuses_to_touch_invalid_or_missing_options() {
    local fixture config live out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/caelestia"
    config="$fixture/home/.config/caelestia/shell.json"
    live="$fixture/state/doctor-live.json"
    out="$(mktemp)"

    printf '{"border": {"rounding": 8}}\n' > "$config"
    printf '{"schema":1,"configDiagnostics":[{"option":"border.missing","message":"unknown option"}]}\n' > "$live"
    run_doctor "$fixture" config.live-diagnostics --live "$live" --fix config.live-diagnostics --json >"$out" 2>/dev/null
    assert_eq "1" "$?" "a missing option is not a successful fix"
    assert_eq "false" "$(check_field "$out" config.live-diagnostics fixed)" "nothing is marked fixed"
    assert_eq '{"border": {"rounding": 8}}' "$(tr -d '\n' < "$config")" "the config is untouched"
    assert_eq "" "$(find "$fixture/home/.config/caelestia" -maxdepth 1 -name 'shell.json.bak-*' -print -quit)" \
        "no backup is made when nothing changes"

    printf '{bad json\n' > "$config"
    printf '{"schema":1,"configDiagnostics":[{"option":"border.screenRounding","message":"unknown option"}]}\n' > "$live"
    run_doctor "$fixture" config.live-diagnostics --live "$live" --fix config.live-diagnostics --json >"$out" 2>/dev/null
    assert_eq "1" "$?" "invalid JSON is refused"
    assert_file_contains "$config" "{bad json" "the unreadable config is untouched"
    assert_eq "" "$(find "$fixture/home/.config/caelestia" -maxdepth 1 -name 'shell.json.bak-*' -print -quit)" \
        "invalid JSON gets no backup"
    rm -f "$out"
}

test_fix_metadata_carries_ui_destinations() {
    local fixture config live out
    fixture="$(new_fixture)"
    mkdir -p "$fixture/home/.config/caelestia" "$fixture/plugins/broken"
    config="$fixture/home/.config/caelestia/shell.json"
    live="$fixture/state/doctor-live.json"
    printf '{"border": {"screenRounding": 2}}\n' > "$config"
    printf '{broken\n' > "$fixture/plugins/broken/metadata.json"
    printf '{"schema":1,"configDiagnostics":[{"option":"border.screenRounding","message":"unknown option"}]}\n' > "$live"
    out="$(mktemp)"

    run_doctor "$fixture" config.live-diagnostics plugins.manifests --live "$live" --json >"$out" 2>/dev/null
    assert_json "the config fix is explicit and removable" "$out" \
        'next(c for c in d["checks"] if c["id"] == "config.live-diagnostics")["fix"]["kind"] == "explicit" and next(c for c in d["checks"] if c["id"] == "config.live-diagnostics")["fix"]["action"] == "remove_config_options"'
    assert_json "the config fix carries its open-config destination" "$out" \
        'next(c for c in d["checks"] if c["id"] == "config.live-diagnostics")["fix"]["ui"] == "open_config" and next(c for c in d["checks"] if c["id"] == "config.live-diagnostics")["fix"]["uiTarget"].endswith("shell.json")'
    assert_json "the manifest fix carries its folder destination" "$out" \
        'next(c for c in d["checks"] if c["id"] == "plugins.manifests")["fix"]["ui"] == "open_folder" and next(c for c in d["checks"] if c["id"] == "plugins.manifests")["fix"]["route"] == "manual"'
    rm -f "$out"
}

run_tests
