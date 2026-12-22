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

# Runs an update on a dynamic scheme with the given shell.json, and prints the color calls.
scheme_calls() {
    local dir
    dir="$(new_tmpdir)"
    mkdir -p "$dir/bin" "$dir/home/.config/caelestia" "$dir/home/.local/state/caelestia/wallpaper"
    recording_stub "$dir/bin" kwriteconfig6 "$dir/other-calls"
    recording_stub "$dir/bin" qdbus6 "$dir/other-calls"
    recording_stub "$dir/bin" caelestia "$dir/calls"
    stub_bin "$dir/bin" kreadconfig6 "printf '%s\n' '5'"
    : > "$dir/wall.png"
    printf '%s' "$dir/wall.png" > "$dir/home/.local/state/caelestia/wallpaper/path.txt"
    printf '%s' '{"name":"dynamic","mode":"dark"}' > "$dir/home/.local/state/caelestia/scheme.json"
    [[ -z "$1" ]] || printf '%s' "$1" > "$dir/home/.config/caelestia/shell.json"

    env -u CAELESTIA_FRESH_INSTALL -u XDG_CONFIG_HOME -u XDG_STATE_HOME \
        "PATH=$dir/bin:$PATH" HOME="$dir/home" bash "$TWEAKS" >/dev/null 2>&1
    calls_to "$dir/calls" caelestia
}

test_an_update_keeps_the_mode_when_the_wallpaper_may_not_pick_it() {
    local calls
    calls="$(scheme_calls '{"services":{"smartScheme":false}}')"

    assert_contains "$calls" "scheme set -n dynamic --no-smart" \
        "with smartScheme off, an update must not let a bright wallpaper turn the desktop light"
    assert_contains "$calls" "wall.png --no-smart" "the wallpaper is applied the same way"
}

test_an_update_lets_the_wallpaper_pick_by_default() {
    local config calls
    for config in "" '{"services":{}}' '{"services":{"smartScheme":true}}' 'not json'; do
        calls="$(scheme_calls "$config")"
        assert_contains "$calls" "scheme set -n dynamic" "the scheme is derived with config '$config'"
        assert_not_contains "$calls" "--no-smart" "the wallpaper still picks with config '$config'"
    done
}

test_the_updater_runs_the_same_step_as_the_checkout_update() {
    assert_file_contains "$REPO_ROOT/src/bin/caelestia-update" 'scripts/09-system-tweaks.sh' \
        "the updater must re-apply the tweaks, or the two update paths leave different systems"
    assert_file_contains "$REPO_ROOT/update.sh" 'scripts/09-system-tweaks.sh' \
        "which is what the checkout update already does"
}

run_tests
