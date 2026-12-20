#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$tests_dir/helpers.sh"

test_app_db_entry_lifetime() {
    local runner output imports
    imports=${CAELESTIA_QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}
    if [[ ! -f "$imports/Caelestia/Models/qmldir" ]]; then
        skip_test "AppDb tests require the built Caelestia plugins"
        return
    fi
    for runner in /usr/lib/qt6/bin/qmltestrunner /usr/lib64/qt6/bin/qmltestrunner \
        /usr/lib/x86_64-linux-gnu/qt6/bin/qmltestrunner qmltestrunner6; do
        if command -v "$runner" >/dev/null 2>&1; then
            if ! output="$(QT_QPA_PLATFORM=offscreen "$runner" -import "$imports" -input "$tests_dir/qml/app_db" 2>&1)"; then
                fail_with_output "the AppDb lifetime tests failed" "$output"
            fi
            return
        fi
    done
    skip_test "Qt 6 qmltestrunner is not installed"
}

run_tests
