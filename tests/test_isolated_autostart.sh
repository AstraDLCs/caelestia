#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AUTOSTART_SCRIPT="$REPO_ROOT/scripts/10-autostart.sh"

run_autostart() {
    local home="$1" stub_dir="$2" log="$3"
    HOME="$home" BUNDLE_DIR="$REPO_ROOT" PATH="$stub_dir:$PATH" \
        bash "$AUTOSTART_SCRIPT" > "$home/run.log" 2>&1
    printf '%s\n' "$?"
}

test_autostart_isolated_and_idempotent() {
    local root home stub_dir log first_hash second_hash status
    root="$(new_tmpdir)"
    home="$root/home"
    stub_dir="$root/bin"
    log="$root/systemctl.log"
    mkdir -p "$home/.config/quickshell/caelestia" "$stub_dir"
    : > "$home/.config/quickshell/caelestia/shell.qml"

    stub_bin "$stub_dir" quickshell 'exit 0'
    stub_bin "$stub_dir" systemctl "printf '%s\n' \"\$*\" >> '$log'; exit 0"

    status="$(run_autostart "$home" "$stub_dir" "$log")"
    assert_status 0 "$status" "the isolated autostart step should succeed"
    assert_file_exists "$home/.local/bin/caelestia-autostart.sh"
    assert_file_exists "$home/.config/systemd/user/caelestia-shell.service"
    assert_file_exists "$home/.local/share/applications/quickshell.desktop"
    assert_contains "$(cat "$home/.config/systemd/user/caelestia-shell.service")" \
        'ExecStart=%h/.local/bin/caelestia-autostart.sh' \
        "the generated unit should use the isolated home layout"
    assert_contains "$(cat "$home/.local/bin/caelestia-autostart.sh")" \
        "export QML2_IMPORT_PATH=\"$home/.local/lib/qt6/qml:$home/.config/quickshell/caelestia\"" \
        "the wrapper should carry the isolated import path"
    assert_contains "$(cat "$log")" '--user enable caelestia-shell.service' \
        "the unit should be enabled through systemctl"

    first_hash="$(sha256sum "$home/.config/systemd/user/caelestia-shell.service" "$home/.local/bin/caelestia-autostart.sh")"
    status="$(run_autostart "$home" "$stub_dir" "$log")"
    assert_status 0 "$status" "repeating the isolated autostart step should succeed"
    second_hash="$(sha256sum "$home/.config/systemd/user/caelestia-shell.service" "$home/.local/bin/caelestia-autostart.sh")"
    assert_eq "$first_hash" "$second_hash" "repeating the step should keep generated file hashes stable"
}

test_the_crash_loop_is_bounded_by_the_unit() {
    local root home stub_dir unit wrapper notifier
    root="$(new_tmpdir)"
    home="$root/home"
    stub_dir="$root/bin"
    mkdir -p "$home/.config/quickshell/caelestia" "$stub_dir"
    : > "$home/.config/quickshell/caelestia/shell.qml"
    stub_bin "$stub_dir" quickshell 'exit 0'
    stub_bin "$stub_dir" systemctl 'exit 0'
    run_autostart "$home" "$stub_dir" "$root/log" >/dev/null

    unit="$(cat "$home/.config/systemd/user/caelestia-shell.service")"
    assert_contains "$unit" 'Restart=on-failure' "a crash is still restarted"
    assert_contains "$unit" 'StartLimitIntervalSec=300' \
        "but RestartSec=5s can never trip the default 10s window, so the limit is stated"
    assert_contains "$unit" 'StartLimitBurst=12' "and the budget is larger than the ladder needs"
    assert_contains "$unit" 'RestartSteps=3' "a failed start backs off instead of every five seconds"
    assert_contains "$unit" 'RestartMaxDelaySec=40s' "up to forty seconds"
    assert_contains "$unit" 'ExecStopPost=/bin/bash' "every exit is recorded"
    assert_contains "$unit" "$home/.config/quickshell/caelestia/scripts/shell-health.sh stop" \
        "by the health helper, from the install's own config directory"
    assert_contains "$unit" 'OnFailure=caelestia-shell-failed.service' \
        "and giving up runs the failure notice once"

    notifier="$home/.config/systemd/user/caelestia-shell-failed.service"
    assert_file_exists "$notifier" "the notice is its own unit"
    assert_contains "$(cat "$notifier")" 'shell-health.sh failed' "which runs the helper's failed command"

    wrapper="$(cat "$home/.local/bin/caelestia-autostart.sh")"
    assert_contains "$wrapper" 'shell-health.sh' "the wrapper asks the helper what this start should do"
    assert_contains "$wrapper" 'safe) export CAELESTIA_SAFE_MODE=1' "and turns safe mode on when it says so"
    assert_contains "$wrapper" 'prepare' "before the launch, not after it"
}

run_tests
