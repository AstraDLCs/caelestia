#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCKSCREEN_DIR="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen"
LOCKSCREEN="$LOCKSCREEN_DIR/LockScreen.qml"
LOCKSCREEN_UI="$LOCKSCREEN_DIR/LockScreenUi.qml"
LOCKSCREEN_MONITORS="$LOCKSCREEN_DIR/LockScreenMonitors.qml"
PASSWORD_PILL="$LOCKSCREEN_DIR/components/PasswordPill.qml"

test_monitor_resolution_is_shared_once_per_greeter() {
    local monitors qmldir
    monitors="$(cat "$LOCKSCREEN_MONITORS")"
    qmldir="$(cat "$LOCKSCREEN_DIR/qmldir")"

    assert_contains "$qmldir" 'singleton LockScreenMonitors 1.0 LockScreenMonitors.qml' \
        "the greeter views share one monitor query singleton"
    assert_contains "$monitors" 'property string configuredOutput: "primary"' \
        "the lock screen follows the primary display unless configured otherwise"
    assert_contains "$monitors" 'connectedSources: ["kreadconfig6 --file kscreenlockerrc --group Greeter --key LockScreenDisplay 2>/dev/null"]' \
        "the configured lock display is read from the lock screen config"
    assert_contains "$monitors" 'connectedSources: ["kscreen-doctor -j 2>/dev/null"]' \
        "and the layout is asked from KScreen once for every view"
    assert_contains "$monitors" 'readonly property bool resolved: root.configLoaded && root.layoutLoaded' \
        "one resolved flag covers both queries"
    assert_contains "$monitors" 'const primary = enabled.find(output => output.priority === 1);' \
        "the primary display is the enabled output with priority 1"
    assert_contains "$monitors" 'return chosen ? chosen.name : root.primaryOutputName;' \
        "a disconnected chosen output falls back to the primary display"
    assert_contains "$monitors" 'function showsOn(screenName: string, screenX: real, screenY: real): bool' \
        "each view asks whether it is the selected output"
    assert_contains "$monitors" 'function outputNameAt(screenName: string, screenX: real, screenY: real): string' \
        "by screen name first, then by layout position"
    assert_contains "$monitors" 'Math.abs(output.pos.x - screenX) <= 2' \
        "matching the view position on both axes"
    assert_contains "$monitors" 'Math.abs(output.pos.y - screenY) <= 2' \
        "when the screen name does not line up with KScreen's name"
    assert_contains "$monitors" 'if (root.configuredOutput === "all")' \
        "the all-outputs value is an explicit case"
    assert_contains "$monitors" 'return here.length === 0 || here === root.targetOutputName;' \
        "only the chosen output reports itself as the lock screen output"
    assert_contains "$monitors" 'if (!root.hasOutputInfo || root.targetOutputName.length === 0)' \
        "an unreadable layout or missing target falls back to showing the prompt everywhere"
}

test_the_greeter_view_picks_its_output_and_wallpaper() {
    local root ui
    root="$(cat "$LOCKSCREEN")"
    ui="$(cat "$LOCKSCREEN_UI")"

    assert_contains "$root" 'readonly property bool showOnThisOutput: LockScreenMonitors.showsOn(Screen.name || "", Screen.virtualX, Screen.virtualY)' \
        "the per-view output comes from the screen this view is on"
    assert_contains "$root" 'showOnThisOutput: root.showOnThisOutput' \
        "and is handed down to the lock UI"
    assert_contains "$root" 'const kids = root.children;' \
        "each greeter view finds its own wallpaper item as a root child"
    assert_contains "$root" 'if (child && child !== lockScreenUi)' \
        "instead of the shared wallpaper context property, which only points at the last view"
    assert_contains "$root" 'wallpaperItem: root.viewWallpaper' \
        "and passes that per-view wallpaper to the lock UI"
    assert_not_contains "$root" 'color: "black"' \
        "the non-selected outputs are frosted wallpaper, not a black cover"
    assert_contains "$ui" 'source: lockScreenUi.wallpaperItem' \
        "so the blur samples the wallpaper in the same window on every monitor"
    assert_not_contains "$ui" 'kscreen-doctor' \
        "the lock UI itself does not query displays"
    assert_not_contains "$ui" 'kreadconfig6' \
        "or read the lock screen config"
    assert_not_contains "$ui" 'windowOutputs' \
        "the per-view output matching lives in the view wrapper"
    assert_not_contains "$ui" 'screenWindowGeometry' \
        "not in the UI layout"
    assert_not_contains "$ui" 'id: monitorFallbackTimer' \
        "and load timeouts are not duplicated per screen"
}

test_only_the_selected_output_shows_the_lock_screen() {
    local ui pill
    ui="$(cat "$LOCKSCREEN_UI")"
    pill="$(cat "$PASSWORD_PILL")"

    assert_contains "$ui" 'property bool showOnThisOutput: true' \
        "the lock UI consumes one boolean for its output"
    assert_contains "$ui" 'readonly property bool monitorResolved: LockScreenMonitors.resolved' \
        "the reveal waits for the shared monitor query"
    assert_contains "$ui" 'if (!ready || !viewVisible || !configLoaded || !monitorResolved)' \
        "before showing on any output"
    assert_contains "$ui" 'if (!lockScreenUi.showOnThisOutput) {' \
        "a frosted view only keeps authenticating and skips the intro animation"
    assert_contains "$ui" 'readonly property bool frosted: !lockScreenUi.showOnThisOutput' \
        "the frost is one derived state"
    assert_contains "$ui" 'opacity: lockScreenUi.showOnThisOutput && lockScreenUi.ready ? lockScreenUi.introContentOpacity : 0.0' \
        "non-selected greeter views hide the login UI while keeping their input focus"
    assert_contains "$ui" 'visible: lockScreenUi.showOnThisOutput && lockScreenUi.ready && opacity > 0' \
        "the lock intro tile only appears on the chosen output"
    assert_not_contains "$ui" 'id: introLayer' \
        "without a wrapper item that only carries visibility"
    assert_contains "$ui" 'visible: lockScreenUi.frosted || lockScreenUi.blurWallpaper || opacity > 0' \
        "non-selected outputs keep the full-screen frost layer visible"
    assert_contains "$ui" 'opacity: lockScreenUi.frosted || lockScreenUi.blurWallpaper || !lockScreenUi.ready ? 1 : 0' \
        "the frost layer stays opaque on non-selected outputs instead of thawing"
    assert_contains "$ui" 'visible: lockScreenUi.frosted || !lockScreenUi.blurWallpaper' \
        "the frost film stays on non-selected outputs even when the main blur is left plain"
    assert_contains "$ui" 'opacity: lockScreenUi.frosted ? 0.50 : 0.45' \
        "the frost matches the lock panel material on non-selected outputs"
    assert_contains "$ui" 'outputVisible: lockScreenUi.showOnThisOutput' \
        "the password pill knows whether its output is shown"
    assert_contains "$pill" 'property bool outputVisible: true' \
        "hidden greeter views keep their input alive without changing the visible pill"
    assert_contains "$pill" 'cursorShape: root.outputVisible && root.showPassword ? Qt.IBeamCursor : Qt.ArrowCursor' \
        "the I-beam pointer only appears on the shown output while the password is revealed"
    assert_contains "$pill" 'cursorDelegate: root.outputVisible && root.showPassword ? revealedCursorDelegate : hiddenCursorDelegate' \
        "and hidden views and the masked field suppress the native text cursor"
    assert_contains "$pill" 'Item { width: 0; height: 0 }' \
        "with a delegate that takes no space"
}

run_tests
