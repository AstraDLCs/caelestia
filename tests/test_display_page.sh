#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="$REPO_ROOT/shell/services/Displays.qml"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/DisplayPage.qml"
MODES="$REPO_ROOT/shell/modules/nexus/pages/display/DisplayModesPage.qml"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"
STATE="$REPO_ROOT/shell/modules/nexus/NexusState.qml"
MENU="$REPO_ROOT/shell/components/controls/Menu.qml"
NEXUS="$REPO_ROOT/shell/modules/nexus/Nexus.qml"
REVERT="$REPO_ROOT/shell/modules/nexus/common/DisplayRevertDialog.qml"

test_kscreen_is_the_only_owner_of_the_layout() {
    local service
    service="$(cat "$SERVICE")"

    assert_contains "$service" 'command: ["kscreen-doctor", "-j"]' \
        "the shell reads the layout from KScreen"
    assert_contains "$service" 'writeProcess.command = ["kscreen-doctor", ...settings]' \
        "and asks KScreen to change it, instead of keeping a second copy"
    assert_contains "$service" 'root.layoutApplied();' \
        "every change has to be read back and announced, so the page and the backlight both catch up"
    assert_contains "$service" 'root.outputs = []' "an unreadable layout must not look like an empty one"
    assert_contains "$service" 'root.available = false' "and has to be reported"
}

test_the_two_reads_do_not_wait_for_each_other() {
    local service
    service="$(cat "$SERVICE")"

    # The layout and the panels behind it are separate questions; asking them in series
    # means the EDID probe is blocked behind kscreen-doctor for no reason.
    assert_not_contains "$service" 'readPanels' "the probe must not be called from the layout read"
    assert_contains "$service" 'panelsProcess.running = true;' "it runs on its own"
    assert_contains "$service" 'command: ["python3", Quickshell.shellPath("scripts/panel_capabilities.py")]' \
        "and finds the outputs itself, so it needs no arguments"
}

test_output_settings_map_onto_the_kscreen_cli() {
    local service
    service="$(cat "$SERVICE")"

    assert_contains "$service" '`output.${name}.${on ? "enable" : "disable"}`' "enabling an output"
    assert_contains "$service" '`output.${name}.mode.${modeId}`' "setting a mode"
    assert_contains "$service" '`output.${name}.scale.${scale}`' "setting the scale"
    assert_contains "$service" '`output.${name}.rotation.${root.rotationName(rotation)}`' "setting the rotation"
    assert_contains "$service" '`output.${name}.hdr.${on ? "enable" : "disable"}`' "setting HDR"
    assert_contains "$service" 'readonly property var rotations: ({ 1: "none", 2: "left", 4: "inverted", 8: "right" })' \
        "KScreen reports the rotation as a power of two, and the names live in one place"
    assert_contains "$service" 'function setRotation(name: string, rotation: int): void' \
        "so the page passes the value it read, not a spelling of it"
    assert_contains "$service" 'function modesFor(output: var): var' \
        "modes are offered largest and fastest first"
}

test_the_page_is_driven_by_the_service() {
    local page
    page="$(cat "$PAGE")"

    assert_contains "$page" 'model: Displays.connected' "one section per connected screen"
    assert_contains "$page" 'readonly property var output: outputSection.modelData' \
        "the section names its screen once instead of repeating modelData"
    assert_contains "$page" 'Displays.setEnabled(outputSection.output.name, checked)' "enabled switch"
    assert_contains "$page" 'Displays.setScale(outputSection.output.name, Number(item.value))' "scale menu"
    assert_contains "$page" 'Displays.setRotation(outputSection.output.name, item.value)' "rotation menu"
    assert_contains "$page" 'Displays.setHdr(outputSection.output.name, checked)' "HDR switch"
    assert_contains "$page" 'enabled: Displays.enabled.length > 1 || !outputSection.output.enabled' \
        "the last enabled screen cannot be switched off"
    assert_contains "$page" 'fallbackText:' "a scale or rotation outside the menu still shows the truth"
    assert_contains "$page" 'Launch.kcm("kcm_touchpad")' \
        "input settings stay with the KCM that owns them"
    assert_contains "$page" 'Launch.kcm("kcm_keyboard")' "and so does the keyboard"
}

test_the_best_scale_for_the_screen_is_named() {
    local page menu

    page="$(cat "$PAGE")"
    menu="$(cat "$MENU")"

    assert_contains "$page" 'function targetDpi(diagonalInches: real): real' \
        "the density aimed for follows how far a screen of that size sits from the eye"
    assert_contains "$page" 'const ideal = pixels / inches / root.targetDpi(inches);' \
        "which turns the panel's own density into the scale that suits it"
    assert_contains "$page" 'const sizeMm = output?.sizeMM;' \
        "reading the size the compositor already reports for the screen"
    assert_contains "$page" 'if (pixels === 0 || millimetres === 0)' \
        "and leaving a panel that reports no size without a recommendation rather than a guess"
    assert_contains "$page" 'recommended: root.recommendedScaleItem(outputSection.output)' \
        "the scale menu is pointed at that preset"
    assert_contains "$menu" 'qsTr("(Recommended)")' "which the menu says next to it"
    assert_contains "$menu" 'property MenuItem recommended: null' \
        "and only for a menu that was pointed at one"
}

test_a_layout_that_cannot_be_read_is_taken_back() {
    local service nexus revert

    service="$(cat "$SERVICE")"
    nexus="$(cat "$NEXUS")"
    revert="$(cat "$REVERT")"

    assert_contains "$service" 'readonly property int revertSeconds: 10' \
        "a new layout is given ten seconds before it is undone"
    assert_contains "$service" 'readonly property bool awaitingKeep: root.revertSecondsLeft > 0' \
        "the countdown is the whole of the state a prompt waits on"
    assert_contains "$service" 'root.previousLayout = root.layoutSettings();' \
        "the layout that was there is kept before the new one replaces it"
    assert_contains "$service" 'const previous = root.previousLayout.slice();' \
        "the snapshot is copied before the property is cleared, because a QML list property aliases its JS value"
    assert_contains "$service" 'writeProcess.command = ["kscreen-doctor", ...previous];' \
        "and is put back through the same CLI it was read from"
    assert_contains "$revert" 'onConfirmed: Displays.keepLayout()' "Keep ends the countdown"
    assert_contains "$revert" 'onCancelled: Displays.revertLayout()' "Revert undoes it at once"
    assert_contains "$revert" 'dismissible: false' "and it cannot be dismissed without answering"
    assert_contains "$nexus" 'function onAwaitingKeepChanged(): void' \
        "the prompt is shown over whatever page made the change"
}

test_the_mode_list_marks_and_applies() {
    local modes
    modes="$(cat "$MODES")"

    assert_contains "$modes" 'model: root.modes' "every mode of the selected output"
    assert_contains "$modes" 'function isCurrent(mode: var): bool' "the current one has to be recognisable"
    assert_contains "$modes" 'delegate: RowButton {' "the rows are the row the rest of Nexus already uses"
    assert_contains "$modes" 'Displays.setMode(root.output.name, String(modeRow.modelData.id))' "applying a mode"
    assert_contains "$modes" 'root.nState.closeSubPage()' "and returning to the screen it came from"
}

test_the_page_is_registered_next_to_its_neighbours() {
    local registry state
    registry="$(cat "$REGISTRY")"
    state="$(cat "$STATE")"

    assert_contains "$registry" 'key: "displays"' "the page has to exist in the registry"
    assert_contains "$registry" 'label: qsTr("Connections & Devices")' "and sit with the hardware pages"
    assert_contains "$registry" 'function categoryIdxForKey(key: string): int' \
        "category indices are looked up, never hardcoded"
    assert_contains "$registry" 'Component { DisplayPage {} }' "the page has to be registered"
    assert_contains "$registry" 'Component { DisplayModesPage {} }' "with its mode list"
    assert_contains "$state" 'property string selectedOutput' "the mode list needs to know which screen it edits"

    local registry_bluetooth registry_displays registry_audio
    registry_bluetooth="$(grep -n 'key: "bluetoothPairing"' "$REGISTRY" | cut -d: -f1)"
    registry_displays="$(grep -n 'key: "displays"' "$REGISTRY" | head -n1 | cut -d: -f1)"
    registry_audio="$(grep -n 'key: "audio"' "$REGISTRY" | cut -d: -f1)"
    assert_eq "yes" "$([ "$registry_bluetooth" -lt "$registry_displays" ] && [ "$registry_displays" -lt "$registry_audio" ] && echo yes)" \
        "display and audio follow connectivity in the registry"
}

SCRIPT="$REPO_ROOT/shell/scripts/panel_capabilities.py"
BRIGHTNESS="$REPO_ROOT/shell/services/Brightness.qml"
PYTHON="$(command -v python3 || command -v python)"

test_hdr_is_only_offered_for_a_panel_that_claims_it() {
    local service page
    service="$(cat "$SERVICE")"
    page="$(cat "$PAGE")"

    assert_contains "$service" 'function supportsHdr(output: var): bool' \
        "HDR must not be offered on a screen that cannot show it"
    assert_contains "$service" 'root.panels[output?.name]?.hdr === true' \
        "and only a panel that says so counts"
    assert_contains "$service" 'Quickshell.shellPath("scripts/panel_capabilities.py")' \
        "the claim comes from the panel's own EDID, not from KScreen"
    assert_contains "$page" 'visible: Displays.supportsHdr(outputSection.output)' \
        "so the switch is absent when the panel is silent"
    assert_contains "$page" 'last: !Displays.supportsHdr(outputSection.output)' \
        "and the row above it keeps the rounded corner"
}

test_hdr_takes_the_wide_gamut_with_it() {
    local service
    service="$(cat "$SERVICE")"

    assert_contains "$service" 'output.${name}.hdr.${on ? "enable" : "disable"}' "HDR is set"
    assert_contains "$service" 'output.${name}.wcg.${on ? "enable" : "disable"}' \
        "together with the wide colour gamut, the way KDE's own switch does it"
}

test_brightness_uses_kwins_output_protocol_instead_of_ddcutil() {
    local brightness
    brightness="$(cat "$BRIGHTNESS")"

    assert_file_not_contains "$BRIGHTNESS" 'ddcutil' \
        "KWin's output management already carries DDC/CI brightness"
    assert_contains "$brightness" 'BrightnessWatcher.setBrightness(modelData.name, value)' \
        "and the brightness service writes through it"
}

test_brightness_survives_a_layout_change() {
    local brightness
    brightness="$(cat "$BRIGHTNESS")"

    assert_contains "$brightness" 'function reassertBrightness(): void' \
        "a layout change must not throw away the brightness the user chose"
    assert_contains "$brightness" 'target: Displays' "the trigger is the display service"
    assert_contains "$brightness" 'function onLayoutApplied(): void' "announcing an applied layout"
    assert_contains "$brightness" 'if (monitor && !monitor.reasserting && monitor.brightness !== value)' \
        "KWin resetting the panel must not be mistaken for the user dimming it"
    assert_contains "$brightness" 'readonly property real reassertNudge: 0.01' \
        "the nudge is a named step, not a number buried in the timer"
    assert_contains "$brightness" 'const value = settling ? target : (target >= 1 ? target - monitor.reassertNudge : target + monitor.reassertNudge)' \
        "KWin ignores a write it already holds, so the panel is nudged off the value first"
    assert_contains "$brightness" 'monitor.writeBrightness(value)' \
        "and the brightness written back to the panel"
}

test_the_edid_decides_what_the_panel_can_show() {
    if [ -z "$PYTHON" ]; then
        skip_test "python3 not installed"
        return
    fi

    local dir hdr sdr
    dir="$("$PYTHON" - <<'PY'
import tempfile

print(tempfile.mkdtemp())
PY
)"
    "$PYTHON" - "$dir" <<'PY'
import sys
from pathlib import Path

out = Path(sys.argv[1])


def edid(eotf):
    base = bytearray(128)
    base[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
    base[126] = 1  # one CTA extension
    # An extended-tag block carrying the HDR Static Metadata payload and its EOTF byte.
    blocks = bytes([0xE6, 0x06, eotf, 0x01, 0x7A, 0x7A, 0x52])
    cta = bytearray(128)
    cta[0] = 0x02
    cta[1] = 0x03
    cta[2] = 4 + len(blocks)
    cta[4:4 + len(blocks)] = blocks
    return bytes(base) + bytes(cta)


(out / "hdr.edid").write_bytes(edid(0x05))  # SDR and PQ
(out / "sdr.edid").write_bytes(edid(0x01))  # SDR only
PY

    hdr="$("$PYTHON" "$SCRIPT" --file "$dir/hdr.edid")"
    sdr="$("$PYTHON" "$SCRIPT" --file "$dir/sdr.edid")"

    assert_contains "$hdr" '"hdr": true' "a panel offering the PQ transfer function can do HDR"
    assert_contains "$sdr" '"hdr": false' "a panel describing only the SDR range cannot"

    rm -rf "$dir"
}

test_primary_position_and_mirror_map_onto_the_kscreen_cli() {
    local service page
    service="$(cat "$SERVICE")"
    page="$(cat "$PAGE")"

    assert_contains "$service" '`output.${name}.primary`' "setting the primary output"
    assert_contains "$service" '`output.${name}.mirror.${target || "none"}`' "mirroring an output"
    assert_contains "$service" 'function setPrimary(name: string): void' \
        "the page calls a setter rather than spelling the command"
    assert_contains "$service" 'function setMirror(name: string, target: string): void'
    assert_contains "$service" 'const pos = root.positionFor(output);' \
        "the previous layout restores positions as well as modes"
    assert_contains "$service" 'output.${output.name}.position.${pos.x},${pos.y}' \
        "KScreen reports position as a pos object, not x/y"
    assert_contains "$service" 'output.${output.name}.primary' \
        "and which output was primary"
    assert_contains "$service" 'const best = root.ordered.find(output => output.priority === 1);' \
        "primary output is the enabled one with priority 1"

    assert_contains "$page" 'label: qsTr("Primary display")'
    assert_contains "$page" 'Displays.setPrimary(item.value)'
    assert_contains "$page" 'label: qsTr("Mirror")'
    assert_contains "$page" 'Displays.setMirror(outputSection.output.name, item.value)'
    assert_contains "$page" 'visible: Displays.enabled.length > 1' \
        "primary and mirror only mean something with two screens on"
    assert_contains "$page" 'id: layoutMenuItem' \
        "menu entries are real MenuItem objects, not plain data"
    assert_contains "$page" 'root.rebuildLayoutMenuItems();' \
        "and are rebuilt when the outputs change"
}

test_extra_display_controls_map_onto_kscreen_and_services() {
    local service page placement overlay loader general
    service="$(cat "$SERVICE")"
    page="$(cat "$PAGE")"
    placement="$(cat "$REPO_ROOT/shell/services/WindowPlacement.qml")"
    overlay="$(cat "$REPO_ROOT/shell/modules/drawers/IdentifyOverlay.qml")"
    loader="$(cat "$REPO_ROOT/shell/modules/ServiceLoader.qml")"
    general="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Config/generalconfig.hpp")"

    assert_contains "$service" '`output.${name}.vrrpolicy.${root.vrrPolicies[policy] ?? "never"}`' \
        "variable refresh rate uses the kscreen vrrpolicy option"
    assert_contains "$service" '`output.${name}.rgbrange.${root.rgbRanges[range] ?? "automatic"}`' \
        "RGB range uses the kscreen rgbrange option"
    assert_contains "$service" '`output.${name}.iccprofile.${path || ""}`' \
        "the colour profile uses the kscreen iccprofile option"
    assert_contains "$service" 'function setProjection(mode: string): void' \
        "projection sets the whole desktop atomically"
    assert_contains "$service" '`output.${output.name}.mirror.${primaryName}`' \
        "duplicate mirrors every other output to the primary"
    assert_contains "$service" 'settings.push(`output.${output.name}.mirror.${root.mirrorOf(output)}`);' \
        "the previous layout records mirroring so reverting a projection switch restores extend or duplicate"
    assert_contains "$service" 'root.previousLayout = root.layoutSettings();' \
        "so the revert button can put back a mirrored or extended layout"
    assert_contains "$service" 'function identifyOutput(name: string): void' \
        "identify flashes a single screen"
    assert_contains "$service" 'interval: 2000' \
        "and clears itself after a moment"

    assert_contains "$page" 'label: qsTr("Projection")'
    assert_contains "$page" 'Displays.setProjection(item.value)'
    assert_contains "$page" 'qsTr("Variable refresh rate")'
    assert_contains "$page" 'Displays.setVrr(outputSection.output.name, item.value)'
    assert_contains "$page" 'qsTr("RGB range")'
    assert_contains "$page" 'Displays.setRgbRange(outputSection.output.name, item.value)'
    assert_contains "$page" 'qsTr("Color profile")'
    assert_contains "$page" 'Displays.setIccProfile(outputSection.output.name, text)'
    assert_contains "$page" 'qsTr("Identify")'
    assert_contains "$page" 'Displays.identifyOutput(outputSection.output.name)'
    assert_contains "$page" 'qsTr("Remember window locations")'
    assert_contains "$page" 'qsTr("Minimize windows on disconnect")'

    assert_contains "$overlay" 'Displays.identifyTarget !== "" && Displays.identifyTarget === win.modelData?.name' \
        "the overlay only shows on the identified screen"
    assert_contains "$overlay" 'WlrLayershell.layer: WlrLayer.Overlay' \
        "and sits above ordinary windows"
    assert_contains "$loader" 'WindowPlacement;' "the placement service must start with the shell"
    assert_contains "$general" 'CONFIG_PROPERTY(bool, rememberWindowLocations, true)'
    assert_contains "$general" 'CONFIG_PROPERTY(bool, minimizeOnMonitorDisconnect, false)'

    assert_contains "$placement" 'function rememberCurrent(): void' \
        "window geometry is remembered per screen set"
    assert_contains "$placement" 'function restoreSaved(): void' \
        "and restored when the same screens return"
    assert_contains "$placement" 'workspace.windowList()' \
        "restore goes through a KWin script, which is what can move a window"
    assert_contains "$placement" 'function minimizeDisconnected(previous: string): void' \
        "windows on a disappeared screen are minimized when asked"
    assert_contains "$placement" 'root.placements[root.signature] = root._saved' \
        "addresses are keyed by the sorted set of connected outputs"
    assert_contains "$placement" 'property bool _pendingRestore: false' \
        "a reconnect must not let the debounced save overwrite the placement it is about to restore"
    assert_contains "$placement" 'if (root._pendingRestore || !GlobalConfig.general.rememberWindowLocations)' \
        "store() has to hold off while a restore is pending"
    assert_not_contains "$placement" 'if (win.output !== target.output)' \
        "a window KWin moved to another screen during the disconnect still has to be restored"
    assert_contains "$placement" 'for (const entry of root.indexWindows(Kwin.windowList))' \
        "minimize-on-disconnect matches windows by identity against the last saved placement"

    assert_contains "$service" 'const source = root.enabled.find(o => o.id === sourceId);' \
        "only the clone carries replicationSource; the mirror source must not look mirrored"
    assert_not_contains "$service" 'output?.clones' \
        "the source's clones list is not what it mirrors"
    assert_contains "$service" 'const primaryName = root.primary?.name ?? root.ordered[0]?.name ?? "";' \
        "projection falls back to the KDE-ordered first output, not kscreen's list order"

    assert_contains "$page" 'item?.destroy();' \
        "rebuilt menu items must not leak their previous instances"
}

test_lock_screen_display_is_chosen_in_monitor_settings() {
    local page service
    page="$(cat "$PAGE")"
    service="$(cat "$SERVICE")"

    assert_contains "$page" 'label: qsTr("Lock screen display")' \
        "the display page should choose which screen shows the lock screen"
    assert_contains "$page" 'subtext: qsTr("Show the lock screen on one screen and leave the others frosted")' \
        "the setting should explain that the other screens stay frosted"
    assert_contains "$service" 'command: ["kreadconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay"]' \
        "the display service reads the current choice from the lock screen config"
    assert_contains "$service" 'lockScreenDisplayWriter.command = ["kwriteconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "LockScreenDisplay", value];' \
        "and writes the choice through the same service"
    assert_contains "$service" 'function setLockScreenDisplay(value: string): void' \
        "so the page calls a setter rather than spelling the command"
    assert_contains "$service" 'if (code !== 0)' \
        "a failed write reads the config back instead of leaving the UI lying"
    assert_contains "$service" 'function lockScreenDisplayLabel(value: string): string' \
        "the service also owns the labels for the stored values"
    assert_contains "$service" 'return qsTr("All displays");' \
        "including the all-outputs value the greeter understands"
    assert_contains "$page" 'onSelected: item => Displays.setLockScreenDisplay(item.value)' \
        "choosing a screen updates the setting through the service"
    assert_contains "$page" 'fallbackText: Displays.lockScreenDisplayLabel(Displays.lockScreenDisplay)' \
        "the current choice is labelled from the shared value mapping"
    assert_contains "$page" 'text: qsTr("Primary display")' \
        "the primary display should be available as the default"
    assert_contains "$page" 'value: "primary"' \
        "following the primary display is an explicit choice"
    assert_contains "$page" 'text: qsTr("All displays")' \
        "the menu should offer every value the greeter accepts"
    assert_contains "$page" 'value: "all"' \
        "including showing the lock UI on all outputs"
    assert_contains "$page" 'root.lockScreenDisplayItems = nextLockScreenDisplay;' \
        "the screen list should be rebuilt when outputs change"
    assert_contains "$page" 'function lockScreenDisplayItem(): MenuItem' \
        "the current lock screen display should be resolved from the setting"
    assert_not_contains "$page" 'kreadconfig6' \
        "config reads live in the display service, not in the page"
    assert_not_contains "$page" 'kwriteconfig6' \
        "config writes live in the display service, not in the page"
}

run_tests