#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCKSCREEN="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/LockScreen.qml"
LOCKSCREEN_UI="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/LockScreenUi.qml"

test_only_the_selected_output_shows_the_lock_screen() {
    local ui root
    ui="$(cat "$LOCKSCREEN_UI")"
    root="$(cat "$LOCKSCREEN")"

    assert_contains "$ui" 'property string lockMonitor: "primary"' \
        "the lock screen follows the primary display unless configured otherwise"
    assert_contains "$ui" 'connectedSources: ["kreadconfig6 --file kscreenlockerrc --group Greeter --key LockScreenDisplay 2>/dev/null"]' \
        "the configured lock display is read from the lock screen config"
    assert_contains "$ui" 'if (name.length > 0)' \
        "an empty config keeps the primary display default"
    assert_contains "$ui" 'lockScreenUi.lockMonitorLoaded = true;' \
        "the reveal waits for the lock display setting"
    assert_contains "$ui" 'connectedSources: ["kscreen-doctor -j 2>/dev/null"]' \
        "each greeter view asks KScreen which output it is on"
    assert_contains "$ui" 'const primary = enabled.find(output => output.priority === 1);' \
        "the primary display is the enabled output with priority 1"
    assert_contains "$ui" 'Math.abs(output.pos.x - geometry.x) <= 2' \
        "a view is matched to its output by the window position"
    assert_contains "$ui" 'Math.abs(output.pos.y - geometry.y) <= 2' \
        "on both axes, since QScreen names are not exposed per greeter view"
    assert_contains "$ui" 'return chosen ? chosen.name : lockScreenUi.primaryOutputName;' \
        "a disconnected chosen output falls back to the primary display"
    assert_contains "$ui" 'return lockScreenUi.windowOutputs.some(output => output.name === lockScreenUi.selectedOutputName);' \
        "only the chosen output reports itself as the lock screen output"
    assert_contains "$ui" 'if (!ready || !viewVisible || !configLoaded || !monitorInfoLoaded || !lockMonitorLoaded)' \
        "the reveal waits for the monitor query and setting before showing on any output"
    assert_contains "$ui" 'visible: lockScreenUi.showOnThisOutput' \
        "the lock intro tile only appears on the chosen output"
    assert_contains "$ui" 'if (!lockScreenUi.configLoaded || !lockScreenUi.monitorInfoLoaded || !lockScreenUi.lockMonitorLoaded)' \
        "the lock UI stays hidden until the monitor choice is known"
    assert_contains "$ui" 'opacity: lockScreenUi.showOnThisOutput ? (lockScreenUi.ready ? lockScreenUi.introContentOpacity : 0.0) : 0.0' \
        "non-selected greeter views hide the login UI while keeping their input focus"
    assert_contains "$ui" 'visible: !lockScreenUi.showOnThisOutput || lockScreenUi.blurWallpaper || opacity > 0' \
        "non-selected outputs keep the full-screen frost layer visible"
    assert_contains "$ui" 'opacity: !lockScreenUi.showOnThisOutput ? 1 : (lockScreenUi.blurWallpaper || !lockScreenUi.ready ? 1 : 0)' \
        "the frost layer stays opaque on non-selected outputs instead of thawing"
    assert_contains "$ui" 'opacity: lockScreenUi.showOnThisOutput ? 0.45 : 0.50' \
        "the frost matches the lock panel material on non-selected outputs"
    assert_contains "$ui" 'visible: !lockScreenUi.blurWallpaper || !lockScreenUi.showOnThisOutput' \
        "the frost film stays on non-selected outputs even when the main blur is left plain"
    assert_not_contains "$root" 'color: "black"' \
        "the non-selected outputs are frosted wallpaper, not a black cover"
    assert_contains "$root" 'const kids = root.children;' \
        "each greeter view finds its own wallpaper item as a root child"
    assert_contains "$root" 'if (kids[i] !== lockScreenUi)' \
        "instead of the shared wallpaper context property, which only points at the last view"
    assert_contains "$root" 'wallpaperItem: root.viewWallpaper' \
        "and passes that per-view wallpaper to the lock UI"
    assert_contains "$ui" 'source: lockScreenUi.wallpaperItem' \
        "so the blur samples the wallpaper in the same window on every monitor"
}

run_tests
