#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TWEAKS="$REPO_ROOT/scripts/09-system-tweaks.sh"

RUN_CALLS=""
RUN_QT_CALLS=""
RUN_OUTPUT=""

run_tweaks() {
    local dir
    dir="$(new_tmpdir)"
    mkdir -p "$dir/bin" "$dir/home"
    recording_stub "$dir/bin" kwriteconfig6 "$dir/calls"
    recording_stub "$dir/bin" qdbus6 "$dir/qdbus-calls"
    stub_bin "$dir/bin" kreadconfig6 "printf '%s\n' '5'"

    RUN_CALLS="$dir/calls"
    RUN_QT_CALLS="$dir/qdbus-calls"
    if [[ "$1" == "1" ]]; then
        RUN_OUTPUT="$(env "PATH=$dir/bin:$PATH" HOME="$dir/home" CAELESTIA_FRESH_INSTALL=1 \
            bash "$TWEAKS" 2>&1)"
    else
        RUN_OUTPUT="$(env -u CAELESTIA_FRESH_INSTALL "PATH=$dir/bin:$PATH" HOME="$dir/home" \
            bash "$TWEAKS" 2>&1)"
    fi
}

written() {
    calls_to "$RUN_CALLS" kwriteconfig6
}

qt_calls() {
    calls_to "$RUN_QT_CALLS" qdbus6
}

test_an_update_does_not_put_back_a_preference_the_user_changed() {
    run_tweaks ""

    assert_not_contains "$(written)" "plasmarc --group OSD" \
        "an update must not switch the KDE OSD off again after someone turned it back on"
    assert_not_contains "$(written)" "ksplashrc --group KSplash" \
        "an update must not switch the Plasma splash off again"
    assert_not_contains "$(written)" "TerminalApplication" \
        "an update must not override a terminal the user chose"
    assert_not_contains "$(qt_calls)" "panels()" \
        "an update must not remove the Plasma panels"
    assert_contains "$RUN_OUTPUT" "Not an install" "the step should say what it left alone"
}

test_an_install_still_applies_them() {
    run_tweaks 1

    assert_contains "$(written)" "--file plasmarc --group OSD --key Enabled false" \
        "a fresh install turns the KDE OSD off"
    assert_contains "$(written)" "--file ksplashrc --group KSplash --key Engine none" \
        "a fresh install turns the Plasma splash off"
    assert_contains "$(written)" "--file kdeglobals --group General --key TerminalApplication konsole" \
        "a fresh install makes Konsole the default terminal"
}

test_the_updater_runs_the_same_step_as_the_checkout_update() {
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" 'scripts/09-system-tweaks.sh' \
        "the updater must re-apply the tweaks, or the two update paths leave different systems"
    assert_file_contains "$REPO_ROOT/update.sh" 'scripts/09-system-tweaks.sh' \
        "which is what the checkout update already does"
}

run_tests
