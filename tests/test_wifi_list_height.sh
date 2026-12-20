#!/usr/bin/env bash
# suite: fast
#
# The Wi-Fi list shows five rows of a longer list and scrolls for the rest. Its height is
# the one thing it cannot read from itself: a ListView builds contentHeight out of the rows
# it has made, so a height derived from that moves as the rows come and go, and the list
# ends up clipped down to whatever the estimate last said.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NETWORK="$REPO_ROOT/shell/modules/bar/popouts/Network.qml"

test_the_height_is_counted_in_rows_not_in_the_list_s_own_estimate() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'const capped = rows * list.rowHeight + (rows - 1) * list.spacing;' \
        "the cap is five row heights, taken from a row"
    assert_contains "$network" 'if (list.rowHeight <= 0)' \
        "before a row has been measured the list still needs a height to start from"
    # A list that already fits under the cap is never clipped by an estimate that has not
    # caught up; a longer one is, because there contentHeight feeds back into itself.
    assert_contains "$network" 'if (list.count <= 5)' \
        "a list short enough to fit takes the larger of the measurement and the cap"
    assert_contains "$network" 'return Math.max(list.contentHeight, capped);' \
        "so its own measurement can only raise the height, never lower it"
    assert_not_contains "$network" 'const rowHeight = (list.contentHeight' \
        "not from contentHeight, which is an estimate the visible height feeds back into"
}

test_the_cap_is_measured_from_the_closed_row() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'const height = networkRow.implicitHeight + Tokens.padding.small * 2 * root.scaleOffset;' \
        "the line of icon and name is what a closed row is, so it is what the cap counts"
    assert_contains "$network" 'onImplicitHeightChanged: if (ethernetItem.implicitHeight > ethernetList.rowHeight) ethernetList.rowHeight = ethernetItem.implicitHeight' \
        "the device list is capped the same way, so it measures the same way"
}

test_the_cap_can_only_grow() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'property real rowHeight: Tokens.font.icon.medium.pointSize * root.fontScale + Tokens.padding.small * 2 * root.scaleOffset' \
        "the cap starts at the line a row is built from, so it is never zero while the row is being made"
    assert_contains "$network" 'if (height > networkList.rowHeight)' \
        "and a row measured mid-rebuild reports less than it will have, which must not shrink the list"
}

test_the_menu_drops_out_of_its_row() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'implicitHeight: Math.round(shown * openHeight)' \
        "the menu's height is what carries the rows below it down"
    assert_contains "$network" 'Behavior on progress {' \
        "and it is animated rather than snapped"
    assert_contains "$network" 'type: Anim.Emphasized' \
        "on a curve that lands flat: one that overshoots runs the height past nothing and back"
    assert_contains "$network" 'clip: true' \
        "with the content clipped to the height it has reached"
}

test_the_button_fades_up_with_the_drop() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'opacity: Math.min(1, Math.max(0, disclosureHost.shown - 0.5) * 2)' \
        "the button is the last thing the window uncovers and it is short, so a reveal alone would"
    assert_contains "$network" 'model: networkItem.active ? root.activeDetails.rows : []' \
        "and the addresses are measured while the menu is shut, so the height it drops to is the" \
            "height it has, not one it measures again once open"
}

test_the_drop_never_leaves_nothing() {
    local network
    network="$(cat "$NETWORK")"

    assert_contains "$network" 'readonly property real shown: Math.max(0, Math.min(1, progress))' \
        "the curve overshoots, and a height that goes past zero and back shakes the rows below"
    assert_contains "$network" 'spacing: Tokens.spacing.extraSmall * root.scaleOffset * disclosureHost.shown' \
        "the gap over the menu has to go with it, or the row grows by a gap and shrinks again at the end"
}

run_tests
