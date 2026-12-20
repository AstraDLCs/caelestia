#!/usr/bin/env bash
set -euo pipefail

fixture_dir=$(cd "$(dirname "$0")" && pwd)
shell_dir="$fixture_dir/../../../shell"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export XDG_RUNTIME_DIR="$test_dir/run" XDG_CONFIG_HOME="$test_dir/config" XDG_DATA_HOME="$test_dir/data"
export XDG_CACHE_HOME="$test_dir/cache" XDG_STATE_HOME="$test_dir/state"
export WAYLAND_DISPLAY=fullscreen-test QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software
# The plugin's QML modules come from a build: ~/.local after a local install, or
# the installed prefix CI builds.
qml_import_path=${CAELESTIA_QML_IMPORT_PATH:-$HOME/.local/lib/qt6/qml}
export QML2_IMPORT_PATH="${QML2_IMPORT_PATH:+$QML2_IMPORT_PATH:}$qml_import_path"
mkdir -m 700 "$XDG_RUNTIME_DIR"
mkdir "$test_dir/probe"
install -Dm644 "$shell_dir/../assets/org.quickshell.desktop" "$XDG_DATA_HOME/applications/org.quickshell.desktop"
cat >"$XDG_DATA_HOME/applications/drawer-test.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Drawer test
Exec=true
Icon=applications-games
DESKTOP
mkdir -p "$XDG_CONFIG_HOME/caelestia"
cat >"$XDG_CONFIG_HOME/caelestia/shell.json" <<'JSON'
{"bar":{"position":"bottom","entries":[{"id":"dock","zone":"middle","enabled":true},{"id":"statusIcon:audio","zone":"right","enabled":true}],"dock":{"pinnedApps":["drawer-test"]}}}
JSON
cp "$fixture_dir/shell.qml" "$test_dir/probe/shell.qml"
ln -s "$shell_dir"/{assets,components,modules,scripts,services,utils} "$test_dir/probe/"

# Arch's KWin binary has CAP_SYS_NICE, which can prevent exec in containers
# whose capability bounding set excludes it. A local copy has no file capability
# and runs the same compositor without requiring additional privileges.
install -m 755 "$(command -v kwin_wayland)" "$test_dir/kwin_wayland"

dbus-run-session -- bash -s -- "$test_dir" <<'SESSION'
set -euo pipefail
test_dir=$1
"$test_dir/kwin_wayland" --virtual --output-count 2 --width 960 --height 640 --no-lockscreen --socket "$WAYLAND_DISPLAY" >"$test_dir/kwin.log" 2>&1 &
kwin_pid=$!
qs_pid=
outside_pid=
cleanup() {
    if ! kill -0 "$kwin_pid" 2>/dev/null; then
        echo "KWin exited unexpectedly; compositor log:" >&2
        cat "$test_dir/kwin.log" >&2
    fi
    if [[ -n "$qs_pid" ]]; then kill "$qs_pid" 2>/dev/null || :; fi
    if [[ -n "$outside_pid" ]]; then kill "$outside_pid" 2>/dev/null || :; fi
    kill "$kwin_pid" 2>/dev/null || :
    wait || :
}
trap cleanup EXIT
for _ in {1..100}; do
    [[ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]] && break
    if ! kill -0 "$kwin_pid" 2>/dev/null; then
        echo "KWin exited before its Wayland socket was ready:" >&2
        cat "$test_dir/kwin.log" >&2
        exit 1
    fi
    sleep 0.05
done
if [[ ! -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ]]; then
    echo "Timed out waiting for KWin's Wayland socket:" >&2
    cat "$test_dir/kwin.log" >&2
    exit 1
fi
# KWin opens the socket before its compositor and effects are initialized.
# Wait for compositing before clients request activation tokens.
compositing=
for _ in {1..200}; do
    compositing=$(qdbus6 org.kde.KWin /Compositor org.kde.kwin.Compositing.active 2>/dev/null || :)
    [[ "$compositing" == true ]] && break
    if ! kill -0 "$kwin_pid" 2>/dev/null; then break; fi
    sleep 0.05
done
if [[ "$compositing" != true ]]; then
    echo "KWin compositing did not become active:" >&2
    qdbus6 org.kde.KWin /Compositor org.kde.kwin.Compositing.compositingNotPossibleReason >&2 || :
    cat "$test_dir/kwin.log" >&2
    exit 1
fi
# Hold the first settings read until the game has already ended.
mkdir "$test_dir/bin"
cat >"$test_dir/bin/kreadconfig6" <<'STUB'
#!/bin/bash
if [[ $* == *"blurEnabled --default true"* && -f $XDG_RUNTIME_DIR/hold-read ]]; then
    touch "$XDG_RUNTIME_DIR/reading"
    for _ in {1..200}; do
        [[ -f $XDG_RUNTIME_DIR/hold-read ]] || break
        sleep .05
    done
fi
exec "$REAL_READ" "$@"
STUB
chmod +x "$test_dir/bin/kreadconfig6"
kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled true
kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor 0.25
REAL_READ=$(command -v kreadconfig6) PATH="$test_dir/bin:$PATH" qs -p "$test_dir/probe" >"$test_dir/qs.log" 2>&1 &
qs_pid=$!
expect() {
    local action=$1 expected=$2 actual=
    for _ in {1..80}; do
        if ! kill -0 "$qs_pid" 2>/dev/null; then cat "$test_dir/qs.log" >&2; return 1; fi
        actual=$(qs ipc --pid "$qs_pid" call test "$action" 2>/dev/null) && [[ "$actual" == "$expected" ]] && return 0
        sleep 0.06
    done
    echo "$action after ${scenario:-startup}: expected $expected, got $actual" >&2
    return 1
}
step() {
    scenario=$1
    cat >"$test_dir/step.js" <<'JS'
const game = workspace.windowList().find(w => w.caption === "Fullscreen test game");
const app = workspace.windowList().find(w => w.caption === "Fullscreen test app");
const outside = workspace.windowList().find(w => w.caption === "Outside game");
const [first, second] = workspace.screenOrder;
JS
    printf '%s\n' "$2" >>"$test_dir/step.js"
    local id
    id=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript "$test_dir/step.js" fullscreen-test)
    qdbus6 org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script.run
    qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript fullscreen-test >/dev/null
    expect outputs "$3"
}

expect ready true
call() { qs ipc --pid "$qs_pid" call test "$@"; }
[[ $(call switchScreens) == true ]] || { echo "Launcher lost its mode on the second screen" >&2; exit 1; }
for delay in 100 0; do
    [[ $(call quickTap "$delay") == true ]] || { echo "Quick tap did not start a hidden session" >&2; exit 1; }
    expect switcherClosed true
done
# Without a release event, missing modifier state can mean the press is still in flight.
call scaleSwitcher
call beforePress
expect switcherVisible true
expect switcherFits true
call filterSwitcher
expect switcherFits true
call clearFilter
expect switcherFits true
call gridLayout
expect switcherFits true
call cancelSwitcher
expect switcherClosed true
call resetSwitcher
step foreground 'workspace.sendClientToScreen(game, first); workspace.sendClientToScreen(app, first); workspace.activeWindow = game;' Virtual-0
# Exercise both an existing drawer behind the game and a freshly mapped one.
call gridLayout
for enabled in false true; do
    if [[ $enabled == true ]]; then qs ipc --pid "$qs_pid" call gameMode enable; fi
    expect gameEnabled "$enabled"
    expect effectsIdle true
    expect fullscreenSettled true
    for attempt in 1 2; do
        [[ $(call openFullscreenGrid) == true ]] || { echo "The grid did not open at full opacity" >&2; exit 1; }
        expect gridFocused true
        if [[ $attempt == 1 ]]; then
            call cancelSwitcher
            expect switcherClosed true
            expect gameActive true
        fi
    done
    call releaseSwitcher
    expect appActive true
    expect switcherClosed true
    step refocus 'workspace.activeWindow = game;' Virtual-0
    expect fullscreenSettled true
done
qs ipc --pid "$qs_pid" call gameMode disable
expect effectsIdle true
call resetSwitcher
step covered 'workspace.activeWindow = app;' none
step lowered 'app.keepBelow = true;' Virtual-0
step raised 'app.keepBelow = false; workspace.raiseWindow(app);' none
step other_output 'workspace.sendClientToScreen(game, second);' Virtual-1
step minimized 'game.minimized = true;' none
step restored 'game.minimized = false; workspace.activeWindow = game;' Virtual-1
step covered_again 'workspace.sendClientToScreen(app, second); workspace.activeWindow = app;' none
step other_desktop 'workspace.createDesktop(1, "test"); app.desktops = [workspace.desktops[1]];' Virtual-1
step current_desktop 'workspace.currentDesktop = workspace.desktops[1];' none
step both_desktops 'game.desktops = [workspace.desktops[0], workspace.desktops[1]]; workspace.activeWindow = game;' Virtual-1
step show_desktop 'workspace.slotToggleShowDesktop();' none
step hide_desktop 'workspace.slotToggleShowDesktop();' Virtual-1
qdbus6 org.kde.ActivityManager /ActivityManager/Activities org.kde.ActivityManager.Activities.AddActivity "Fullscreen test" >/dev/null
step other_activity 'game.activities = workspace.activities.filter(id => id !== workspace.currentActivity);' none
step current_activity 'game.activities = workspace.activities; workspace.activeWindow = game;' Virtual-1
step drawer_output 'workspace.sendClientToScreen(game, first); workspace.activeWindow = game;' Virtual-0
call openLauncher
expect launcherReady true
[[ $(call crossDock) == true ]] || { echo "The pinned dock item is missing" >&2; exit 1; }
expect launcherReady true
[[ $(call clickAudio) == true ]] || { echo "The audio icon is missing" >&2; exit 1; }
expect audioOpen true
step dismiss 'workspace.activeWindow = game;' Virtual-0
expect suppressed true
step covered_for_preview 'workspace.sendClientToScreen(app, first); workspace.activeWindow = app;' none
expect barOpen true
[[ $(call crossDock) == true ]] || { echo "The pinned dock item is missing" >&2; exit 1; }
expect dockPreview true

# A reload builds a new bridge over the window handles the plugin already holds,
# so a window from another client must still be followed afterwards.
mkdir "$test_dir/outside"
cat >"$test_dir/outside/shell.qml" <<'QML'
import QtQuick
import Quickshell
ShellRoot { Window { title: "Outside game"; visibility: Window.FullScreen } }
QML
qs -p "$test_dir/outside" >"$test_dir/outside.log" 2>&1 &
outside_pid=$!
expect outsideOpen true
step outside 'workspace.sendClientToScreen(outside, second); workspace.activeWindow = outside;' Virtual-1

# With three windows, holding Alt cycles onward but two separate taps toggle.
step order_game 'workspace.activeWindow = game;' Virtual-0,Virtual-1
expect activeTitle "Fullscreen test game"
step order_app 'workspace.activeWindow = app;' Virtual-1
expect activeTitle "Fullscreen test app"
step order_outside 'workspace.activeWindow = outside;' Virtual-1
expect activeTitle "Outside game"
call pressTab
expect selectedTitle "Fullscreen test app"
call pressTab
expect selectedTitle "Fullscreen test game"
call cancelSwitcher
for late in false true; do
    pair=$(call twoTaps "$late")
    [[ $pair == "Fullscreen test app,Outside game" ]] || { echo "Two taps (late=$late) selected $pair" >&2; exit 1; }
    expect switcherClosed true
    expect focusSettled true
    expect activeTitle "Outside game"
done

# Press Alt again before the delayed release runs, then deliver Tab later.
[[ $(call rePressAlt) == true ]] || { echo "Re-pressing Alt kept the released session open" >&2; exit 1; }
expect activeTitle "Fullscreen test app"
call pressTab
expect selectedTitle "Outside game"
call releaseAlt
expect activeTitle "Outside game"

# An intermediate activation during the switch must not displace its origin.
call pressTab
expect selectedTitle "Fullscreen test app"
step intermediate 'workspace.activeWindow = game;' Virtual-0,Virtual-1
expect activeTitle "Fullscreen test game"
call releaseAlt
expect activeTitle "Fullscreen test app"
call pressTab
expect selectedTitle "Outside game"
call releaseAlt
expect activeTitle "Outside game"
expect outputs Virtual-1

mode() { qs ipc --pid "$qs_pid" call gameMode "$@"; }
# The user can turn off Game Mode until the game ends, even across a reload.
marker="$XDG_RUNTIME_DIR/caelestia-game-output"
echo Virtual-1 >"$marker"
expect gameEnabled true
mode disable
expect gameEnabled false
expect effectsIdle true
loaded=$(call loadedAt)
# Quickshell reloads in place when shell.qml changes. The reloaded probe has no windows of its own.
grep -v '^    Window {' "$test_dir/probe/shell.qml" >"$test_dir/reloaded.qml"
cat "$test_dir/reloaded.qml" >"$test_dir/probe/shell.qml"
for _ in {1..80}; do
    [[ $(call loadedAt 2>/dev/null || :) != "$loaded" ]] && break
    sleep 0.06
done
[[ $(call loadedAt) != "$loaded" ]] || { echo "The probe did not reload" >&2; exit 1; }
expect helperActive true
expect gameEnabled false
rm "$marker"
expect helperActive false
step outside_minimized 'outside.minimized = true;' none
step outside_restored 'outside.minimized = false; workspace.activeWindow = outside;' Virtual-1

# The three flags are Game Mode, the native drawer window and the desktop window.
step game_output 'workspace.sendClientToScreen(outside, first); workspace.activeWindow = outside;' Virtual-0
# Load desktop widgets after the reload so this test does not tear down resource polling.
call loadDesktop
expect gameSurfaces false,true,true
touch "$XDG_RUNTIME_DIR/hold-read"
echo Virtual-0 >"$marker"
expect gameSurfaces true,false,false
for _ in {1..80}; do
    [[ -e "$XDG_RUNTIME_DIR/reading" ]] && break
    sleep .05
done
[[ -e "$XDG_RUNTIME_DIR/reading" ]]
rm "$marker"
expect gameSurfaces false,true,true
expect effectsIdle false
rm "$XDG_RUNTIME_DIR/hold-read"
expect effectsIdle true
[[ ! -e "$XDG_CACHE_HOME/caelestia/gamemode-state" ]]
[[ $(kreadconfig6 --file kwinrc --group Plugins --key blurEnabled) == true ]]
[[ $(kreadconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor) == 0.25 ]]
echo Virtual-1 >"$marker"
expect gameSurfaces true,true,true
echo Virtual-0 >"$marker"
expect gameSurfaces true,false,false
call showToast
expect gameSurfaces true,true,false
call closeToast
expect gameSurfaces true,false,false
expect cutOffToast false
call osd true
expect gameSurfaces true,true,false
call osd false
expect gameSurfaces true,false,false
call openLauncher
expect launcherReady true
call closeLauncher
expect gameSurfaces true,false,false
step game_minimized 'outside.minimized = true;' none
expect gameSurfaces true,true,true
step game_resumed 'outside.minimized = false; workspace.activeWindow = outside;' Virtual-0
expect gameSurfaces true,false,false
mode disable
expect gameSurfaces false,true,true
expect helperActive true
rm "$marker"
expect helperActive false
expect gameSurfaces false,true,true
mode enable
expect gameSurfaces true,false,false
echo Virtual-1 >"$marker"
expect helperActive true
expect gameSurfaces true,false,false
rm "$marker"
expect helperActive false
expect gameSurfaces true,false,false
mode disable
expect gameSurfaces false,true,true

# Move a real window to the reloaded drawer and interrupt the first close.
step preview_output 'outside.fullScreen = false; workspace.sendClientToScreen(outside, first); workspace.activeWindow = outside;' none
scenario=overview
call setOverview true
expect hasOverviewPreview true
call setOverview false
call setOverview true
expect hasOverviewPreview true
call setOverview false
expect hasOverviewPreview false
call setOverview true
expect hasOverviewPreview true
call setOverview false
expect hasOverviewPreview false

echo "Fullscreen stacking and drawer tests passed."
SESSION
