#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_ROOT="$REPO_ROOT/shell"
MODULES_DIR="$SHELL_ROOT/modules"
PERF_DIR="$MODULES_DIR/dashboard/performance"

# Any shrink-wrapped QML component (implicitWidth: layout.implicitWidth ...) that
# displays live-updating Units.format* values must reserve width via TextMetrics
# and Layout.minimumWidth so changing values cannot shift surrounding layouts.
test_shrink_wrapped_modules_with_dynamic_units_reserve_width() {
    local file rel
    while IFS= read -r -d '' file; do
        if grep -qE 'implicitWidth:[[:space:]]*layout\.implicitWidth' "$file" && \
           grep -qE 'Units\.format(KibUsage|Bytes|SensorTemp|Duration)\(' "$file"; then
            rel="${file#"$REPO_ROOT/"}"
            assert_file_contains "$file" 'TextMetrics {' \
                "$rel shrink-wraps layout.implicitWidth with dynamic Units.format* text and must reserve width via TextMetrics"
            assert_file_contains "$file" 'Layout.minimumWidth:' \
                "$rel must bind Layout.minimumWidth to prevent horizontal layout shifts"
        fi
    done < <(find "$MODULES_DIR" -type f -name '*.qml' -print0 | sort -z)
}

test_memory_and_storage_cards_center_and_align_reserved_width() {
    assert_file_contains "$PERF_DIR/MemoryCard.qml" 'horizontalAlignment: Text.AlignHCenter' \
        "MemoryCard usage text must stay centered inside its reserved width"
    assert_file_contains "$PERF_DIR/MemoryCard.qml" '/ 2) * 2' \
        "MemoryCard reserved width must be an even integer to avoid half-pixel offsets"
    assert_file_contains "$PERF_DIR/StorageCard.qml" '/ 2) * 2' \
        "StorageCard reserved width must be an even integer to avoid half-pixel offsets"
}

test_dashboard_content_width_is_even_aligned() {
    local content_qml="$MODULES_DIR/dashboard/Content.qml"

    assert_file_contains "$content_qml" 'nonAnimWidth: dashboardTabs.length > 0 ? Math.ceil((view.implicitWidth + viewWrapper.anchors.margins * 2) / 2) * 2 : 0' \
        "Dashboard Content.nonAnimWidth must round up to an even integer to prevent half-pixel centering blur"
    assert_file_contains "$content_qml" 'nonAnimHeight: dashboardTabs.length > 0 ? Math.ceil(' \
        "Dashboard Content.nonAnimHeight must round up to an integer"
}

run_tests
