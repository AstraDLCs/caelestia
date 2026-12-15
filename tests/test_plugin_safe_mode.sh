#!/usr/bin/env bash
# suite: fast
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

run_safe_mode() {
    local temp="$1"
    shift
    RECOVERY_SYSTEMCTL_LOG="$temp/log" \
        PATH="$temp:$PATH" \
        CAELESTIA_SHELL_CONFIG="$temp/config/shell.qml" \
        XDG_STATE_HOME="$temp/state" \
        bash "$ROOT/src/bin/caelestia" safe-mode "$@"
}

test_safe_mode_writes_the_flag_and_restarts() {
    local temp output
    temp="$(mktemp -d)"
    mkdir -p "$temp/config/scripts"
    : > "$temp/config/shell.qml"
    cp "$ROOT/shell/scripts/shell-health.sh" "$temp/config/scripts/shell-health.sh"
    cat > "$temp/systemctl" <<'MOCK'
#!/bin/bash
printf '%s\n' "$*" >> "$RECOVERY_SYSTEMCTL_LOG"
MOCK
    chmod +x "$temp/systemctl"

    run_safe_mode "$temp" on >/dev/null
    assert_file_exists "$temp/state/caelestia/safe-mode" "on writes the flag the wrapper reads"
    run_safe_mode "$temp" off >/dev/null
    assert_file_missing "$temp/state/caelestia/safe-mode" "off clears it"

    output="$(cat "$temp/log")"
    assert_contains "$output" 'restart caelestia-shell.service' 'the shell should reload after the flag changes'
    assert_contains "$output" 'unset-environment CAELESTIA_SAFE_MODE' \
        'the old session variable is cleared so it cannot outvote the flag'
    if run_safe_mode "$temp" invalid >/dev/null 2>&1; then
        fail 'an invalid mode should fail'
    fi
    assert_eq 6 "$(wc -l < "$temp/log")" 'invalid mode should not change anything or restart'
    rm -rf "$temp"
}

run_tests