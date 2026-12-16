#!/usr/bin/env bash
# suite: fast

set -uo pipefail

tests_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$tests_dir/helpers.sh"

test_window_switcher_model() {
    local runner output
    for runner in /usr/lib/qt6/bin/qmltestrunner /usr/lib64/qt6/bin/qmltestrunner \
        /usr/lib/x86_64-linux-gnu/qt6/bin/qmltestrunner qmltestrunner6; do
        if command -v "$runner" >/dev/null 2>&1; then
            if ! output="$(QT_QPA_PLATFORM=offscreen "$runner" -input "$tests_dir/qml/window_switcher" 2>&1)"; then
                fail_with_output "the window switcher model tests failed" "$output"
            fi
            return
        fi
    done
    skip_test "Qt 6 qmltestrunner is not installed"
}

run_tests
