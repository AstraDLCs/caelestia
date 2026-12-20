#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIFI_JS="$REPO_ROOT/shell/services/wifi.js"
NMCLI="$REPO_ROOT/shell/services/Nmcli.qml"
ICONS="$REPO_ROOT/shell/utils/Icons.qml"
STATUS="$REPO_ROOT/shell/modules/bar/components/StatusIcon.qml"
DETAIL="$REPO_ROOT/shell/modules/nexus/pages/network/NetworkDetailPage.qml"
SAVED="$REPO_ROOT/shell/modules/nexus/pages/network/SavedNetworksPage.qml"
SIGNAL="$REPO_ROOT/shell/services/WifiSignal.qml"
NMQT="$REPO_ROOT/shell/plugin/src/Caelestia/Services/NmQt.cpp"

check_wifi() { check_js "$1" "$WIFI_JS" Wifi "$2"; }

test_the_link_signal_comes_from_proc_without_a_fork() {
    check_wifi "proc net wireless exposes the link level" '
const sample = "Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE\n face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22\n wlan0: 0000   70.  -45.  -256        0      0      0      0        0        0\n";
assert.strictEqual(Wifi.levelOf(sample, "wlan0"), -45, "a plain link row");
assert.strictEqual(Wifi.levelOf("wlan0: 0000 70. -67.5 -256 0 0 0 0 0 0\n", "wlan0"), -67.5, "the level is not always whole");
assert.strictEqual(Wifi.levelOf("wlan1: 0000 70. -45. -256 0 0 0\n", "wlan0"), null, "only the requested interface counts");
assert.strictEqual(Wifi.levelOf("wlan0: 0000 70. -256. -256 0 0 0\n", "wlan0"), null, "the noise sentinel is not a reading");
assert.strictEqual(Wifi.levelOf("", "wlan0"), null, "no output is not a signal");
assert.strictEqual(Wifi.levelOf(null, null), null, "and a missing field does not throw");
'
}

test_the_reading_is_one_number_with_one_unknown() {
    check_wifi "a caller should not have to turn a null into a zero" '
assert.strictEqual(Wifi.qualityFromProc("wlan0: 0000 70. -45. -256 0 0 0\n", "wlan0"), 100, "a full reading");
assert.strictEqual(Wifi.qualityFromProc("wlan0: 0000 60. -68. -256 0 0 0\n", "wlan0"), 64, "and a middling one");
assert.strictEqual(Wifi.qualityFromProc("", "wlan0"), -1, "no link is unknown, not zero");
assert.strictEqual(Wifi.qualityFromProc("wlan0: 0000 60. -256. -256 0 0 0\n", "wlan0"), -1, "nor is the sentinel a dead link");
'
}

test_dbm_maps_onto_the_scale_the_icons_use() {
    check_wifi "the icon buckets are percentages, so dBm has to become one" '
assert.strictEqual(Wifi.qualityOf(-45), 100, "next to the router is a full signal");
assert.strictEqual(Wifi.qualityOf(-50), 100, "as is anything better than -50 dBm");
assert.strictEqual(Wifi.qualityOf(-30), 100, "which clamps, rather than overflowing");
assert.strictEqual(Wifi.qualityOf(-60), 80, "ten dB down is four fifths");
assert.strictEqual(Wifi.qualityOf(-70), 60, "and the rest of the scale is linear");
assert.strictEqual(Wifi.qualityOf(-75), 50, "half way");
assert.strictEqual(Wifi.qualityOf(-100), 0, "nothing at all");
assert.strictEqual(Wifi.qualityOf(-120), 0, "and it clamps at the bottom too");
assert.strictEqual(Wifi.qualityOf(null), null, "no reading is not a reading");
'
}

test_a_full_signal_reaches_the_full_icon() {
    assert_file_contains "$ICONS" 'if (strength >= 80)' "the top bucket is still 80 and up"
    assert_file_contains "$STATUS" 'Icons.getNetworkIcon(WifiSignal.strength)' \
        "and the bar asks for the link's strength"
}

test_the_link_reading_has_its_own_owner() {
    assert_file_contains "$SIGNAL" 'readonly property int strength: root.reading >= 0 ? root.reading : (Nmcli.active?.strength ?? 0)' \
        "the live reading wins and NetworkManager is the fallback"
    assert_file_contains "$SIGNAL" 'path: "/proc/net/wireless"' \
        "the live reading comes from the wireless proc table without spawning iw"
    assert_file_contains "$SIGNAL" 'Wifi.qualityFromProc(wirelessFile.text(), root.interfaceName)' \
        "the proc text is parsed in process"
    assert_file_not_contains "$SIGNAL" 'command: ["iw"' \
        "no external iw process is spawned to read the link"
    assert_file_contains "$NMQT" '&NetworkManager::AccessPoint::signalStrengthChanged' \
        "the access point's strength changes are connected in process"
    assert_file_contains "$NMQT" 'void NmQt::onActiveAccessPointStrengthChanged(int strength)' \
        "strength updates do not rebuild the whole network list"
    assert_file_contains "$NMQT" 'details[QStringLiteral("interface")] = wifiDev->interfaceName();' \
        "the interface to ask about comes from the service that owns the device"
    assert_file_not_contains "$NMCLI" 'iw", "dev"' \
        "and the NetworkManager adapter stays an adapter"
}

test_the_whole_shell_shows_one_signal() {
    assert_file_contains "$STATUS" 'Icons.getNetworkIcon(WifiSignal.strength)' \
        "the bar draws the link's strength"
    assert_file_contains "$DETAIL" 'qsTr("%1%").arg(root.isActive ? WifiSignal.strength : root.ap.strength)' \
        "and the connection page prints the same number, rather than NetworkManager's snapshot"
    assert_file_contains "$SAVED" 'Icons.getNetworkIcon(saved.isActive ? WifiSignal.strength : saved.ap.strength' \
        "as does the saved-network row when it is the live link"
}

run_tests
