#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ICONS="$REPO_ROOT/shell/utils/Icons.qml"

test_a_sink_turned_to_zero_looks_muted() {
    check_qml_function "zero volume draws the same silent glyph as the mute button" "$ICONS" getVolumeIcon '
assert.strictEqual(getVolumeIcon(0, false), "no_sound");
assert.strictEqual(getVolumeIcon(0, true), "no_sound");'
}

test_the_icon_still_follows_the_level_above_zero() {
    check_qml_function "the waves step up with the volume level" "$ICONS" getVolumeIcon '
assert.strictEqual(getVolumeIcon(0.01, false), "volume_mute");
assert.strictEqual(getVolumeIcon(0.33, false), "volume_mute");
assert.strictEqual(getVolumeIcon(0.34, false), "volume_down");
assert.strictEqual(getVolumeIcon(0.66, false), "volume_down");
assert.strictEqual(getVolumeIcon(0.67, false), "volume_up");
assert.strictEqual(getVolumeIcon(1, false), "volume_up");
assert.strictEqual(getVolumeIcon(1, true), "no_sound");'
}

test_a_microphone_turned_to_zero_looks_off() {
    check_qml_function "a muted or silent microphone is crossed out" "$ICONS" getMicVolumeIcon '
assert.strictEqual(getMicVolumeIcon(0, false), "mic_off");
assert.strictEqual(getMicVolumeIcon(0.5, false), "mic");
assert.strictEqual(getMicVolumeIcon(0.5, true), "mic_off");'
}

run_tests
