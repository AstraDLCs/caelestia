#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
source "$tests_dir/helpers.sh"

test_resource_polling_survives_reload() {
    local imports=${CAELESTIA_QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml} dir output status
    if [[ ! -f "$imports/Caelestia/Services/qmldir" ]] || ! command -v quickshell >/dev/null || ! command -v dbus-run-session >/dev/null; then
        skip_test "Resource polling tests require Quickshell, D-Bus and the built Caelestia plugins"
        return
    fi

    dir=$(mktemp -d) || { fail "Could not create a temporary directory"; return; }
    output=$(HOME="$dir" XDG_RUNTIME_DIR="$dir" XDG_CONFIG_HOME="$dir/config" XDG_CACHE_HOME="$dir/cache" \
        XDG_DATA_HOME="$dir/data" XDG_STATE_HOME="$dir/state" QML2_IMPORT_PATH="$imports" \
        QT_QPA_PLATFORM=offscreen QS_NO_RELOAD_POPUP=1 \
        dbus-run-session -- timeout -k 1 10 quickshell -p "$tests_dir/qml/ticking_service" 2>&1)
    status=$?
    rm -rf -- "$dir"
    if [[ $status != 0 || "$output" != *"Resource polling survived two reloads"* || "$output" == *"Dead lock detected"* ]]; then
        fail_with_output "Resource polling stalled during reload (exit $status)" "$output"
    fi
}

run_tests
