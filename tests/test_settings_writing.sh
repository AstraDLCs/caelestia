#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$REPO_ROOT/tools/check_settings_writing.py"

test_labels_follow_the_settings_guidance() {
    if ! command -v python3 >/dev/null 2>&1; then
        skip_test "python3 is not installed"
        return 0
    fi

    local output
    if ! output="$(cd "$REPO_ROOT" && python3 "$CHECK" 2>&1)"; then
        fail "settings labels drift from the guidance: $output"
    fi
}

test_a_restart_is_a_badge_not_a_sentence() {
    local row="$REPO_ROOT/shell/components/controls/SettingsRow.qml"
    assert_file_contains "$row" 'property string badge' \
        "a row needs somewhere to put a badge"
    assert_file_contains "$row" 'Badge {' \
        "and the badge has to be rendered next to the label"
}

test_one_page_owns_the_text_scale() {
    local typography="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/TypographyPage.qml"
    local accessibility="$REPO_ROOT/shell/modules/nexus/pages/services/AccessibilityPage.qml"

    assert_file_contains "$typography" 'setting: "scale"' "the text scale lives on the typography page"
    assert_not_contains "$(cat "$accessibility")" 'setting: "scale"' \
        "and nowhere else: two copies of one setting is how they drift apart"
    assert_file_contains "$accessibility" 'qsTr("KDE text size")' \
        "accessibility points at KDE's own text size instead of shadowing it"
}

run_tests
