#!/usr/bin/env bash
# suite: fast
#

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NMCLI="$REPO_ROOT/shell/services/Nmcli.qml"

test_a_network_that_goes_away_is_kept_for_a_moment() {
    local nmcli
    nmcli="$(cat "$NMCLI")"

    assert_contains "$nmcli" 'if (root.wifiEnabled && now - since < root.networkGrace)' \
        "a scan emptying the cache must not empty the list a panel is showing"
    assert_contains "$nmcli" 'missingSince[key] = since;' \
        "the clock starts when the network was first missed, not when the last scan ran"
}

test_a_network_that_stays_away_is_dropped() {
    local nmcli
    nmcli="$(cat "$NMCLI")"

    assert_contains "$nmcli" 'ap.destroy();' \
        "a network that is out of range for good is still let go"
}

test_a_network_is_its_name_not_its_access_point() {
    local nmcli
    nmcli="$(cat "$NMCLI")"

    assert_not_contains "$nmcli" 'const key = raw.bssid || raw.ssid;' \
        "the backend picks a different access point of the same name as the scan changes, and a" \
            "key on the address would make one network look like two"
    assert_contains "$nmcli" 'oldMap.set(ap.ssid, ap);' \
        "a row is one network name"
}

test_the_grace_is_long_enough_to_cover_a_scan() {
    local nmcli
    nmcli="$(cat "$NMCLI")"

    assert_contains "$nmcli" 'readonly property int networkGrace: 120000' \
        "NetworkManager rescans every couple of minutes, so the hold has to outlast one"
}

run_tests
