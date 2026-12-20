#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEXUS="$REPO_ROOT/shell/modules/nexus"
CONTROLS="$REPO_ROOT/shell/components/controls"

test_groups_own_their_own_spacing() {
    local hacks
    hacks="$(cd "$REPO_ROOT" && git grep -nE "Layout\.topMargin: Tokens\.spacing\.extraSmall / 2 - parent\.spacing" -- shell/modules/nexus 2>/dev/null || true)"
    assert_eq "" "$hacks" \
        "a group's spacing belongs to the group, not to every row inside it (found: $hacks)"
}

test_row_geometry_is_defined_once() {
    local duplicated=""
    for type in ToggleRow SelectRow StepperRow NavRow RowButton; do
        if grep -q "anchors.leftMargin" "$NEXUS/common/$type.qml"; then
            duplicated="$duplicated $type"
        fi
    done
    assert_eq "" "$duplicated" \
        "a row's padding belongs to SettingsRow, not to each row type (duplicated in:$duplicated)"
}

test_the_section_container_assigns_the_outer_radii() {
    local section="$CONTROLS/SettingsSection.qml"
    assert_file_contains "$section" 'rows[i].attachToGroup(i, rows.length)' \
        "the group hands each row its place, rather than every call site setting it"
    local row="$CONTROLS/ConnectedRect.qml"
    assert_file_contains "$row" 'first = index === 0' \
        "the first row of a group is decided by the group"
    assert_file_contains "$row" 'last = index === count - 1' \
        "as is the last"
    assert_file_contains "$row" 'showDivider = index > 0' \
        "and where the dividers go"
}

test_a_group_that_is_off_says_why() {
    local section="$CONTROLS/SettingsSection.qml"
    assert_file_contains "$section" 'property string disabledReason' \
        "a disabled group has somewhere to explain itself"
    assert_file_contains "$section" 'opacity: root.enabled ? 1 : 0.5' \
        "and reads as disabled"
}

test_every_row_type_shares_one_row_base() {
    local row="$CONTROLS/SettingsRow.qml"
    assert_file_contains "$row" 'Accessible.role' "rows are announced to a screen reader"
    assert_file_contains "$row" 'activeFocusOnTab: root.rowActivatable' \
        "and destination rows join the tab order"
    for type in ToggleRow SelectRow StepperRow NavRow RowButton; do
        assert_file_contains "$NEXUS/common/$type.qml" 'SettingsRow {' "$type builds on the shared row"
    done
}

test_section_actions_are_bound_to_action_slot() {
    assert_file_contains "$NEXUS/common/SectionAction.qml" 'import qs.services' \
        "SectionAction must import qs.services for Colours"
    local bare
    bare="$(cd "$REPO_ROOT" && git grep -nE '^[[:space:]]*SectionAction[[:space:]]*\{' -- shell/modules/nexus 2>/dev/null || true)"
    assert_eq "" "$bare" \
        "SectionAction must be assigned to SettingsSection.action (found bare usages: $bare)"
}

run_tests
