#!/usr/bin/env bash
# suite: fast
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

test_reports_missing_library_without_misidentifying_a_working_module() {
    command -v cc >/dev/null || { skip_test 'C compiler not installed'; return; }
    command -v ldd >/dev/null || { skip_test 'ldd not installed'; return; }
    local temp output rc notification_count
    temp="$(mktemp -d)"
    mkdir -p "$temp/import path/Caelestia/Test" "$temp/other plugins" "$temp/bin" "$temp/runtime"
    cat > "$temp/bin/notify-send" <<'MOCK'
#!/bin/bash
printf 'notification\n' >> "$RECOVERY_NOTIFICATION_LOG"
MOCK
    chmod +x "$temp/bin/notify-send"
    # Even the first missing-library check can notify and write a marker.
    local -x XDG_RUNTIME_DIR="$temp/runtime"
    local -x PATH="$temp/bin:$PATH"
    local -x QML2_IMPORT_PATH="$temp/import path"
    local -x RECOVERY_NOTIFICATION_LOG="$temp/notifications"

    printf 'int dependency(void) { return 1; }\n' > "$temp/dependency.c"
    printf 'extern int dependency(void); int module(void) { return dependency(); }\n' > "$temp/module.c"
    cc -shared -fPIC "$temp/dependency.c" -Wl,-soname,librecoveryfixture.so -o "$temp/librecoveryfixture.so"
    cc -shared -fPIC "$temp/module.c" -L"$temp" -lrecoveryfixture -Wl,-rpath,"$temp" -o "$temp/import path/Caelestia/Test/libcaelestia-fixture.so"
    output="$(bash "$ROOT/shell/scripts/check-qml-libraries.sh" 2>&1)"; rc=$?
    assert_eq "$rc" 0 'working dependencies should pass'
    rm "$temp/librecoveryfixture.so"
    output="$(bash "$ROOT/shell/scripts/check-qml-libraries.sh" 2>&1)"; rc=$?
    assert_eq "$rc" 1 'a missing dependency should be detected'
    assert_contains "$output" 'librecoveryfixture.so => not found' 'the missing library should be named'
    assert_contains "$output" 'libcaelestia-fixture.so' 'the broken module should be named'

    for _ in 1 2; do
        bash "$ROOT/shell/scripts/check-qml-libraries.sh" >/dev/null 2>&1 || true
    done
    notification_count="$(wc -l < "$temp/notifications")"
    assert_eq 1 "$notification_count" 'restarts should not flood notifications'
    cc -shared -fPIC "$temp/dependency.c" -Wl,-soname,librecoveryfixture.so -o "$temp/librecoveryfixture.so"
    bash "$ROOT/shell/scripts/check-qml-libraries.sh" >/dev/null 2>&1
    assert_file_missing "$temp/runtime/caelestia-missing-libraries-notified"
    rm "$temp/librecoveryfixture.so"
    bash "$ROOT/shell/scripts/check-qml-libraries.sh" >/dev/null 2>&1 || true
    notification_count="$(wc -l < "$temp/notifications")"
    assert_eq 2 "$notification_count" 'a new failure after repair should notify again'
    rm -rf "$temp"
}

run_tests
