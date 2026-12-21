#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$REPO_ROOT/shell/plugin/src/Caelestia/Config/appearanceconfig.hpp"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/AppearancePage.qml"
CORNERS_PAGE="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/WindowCornersPage.qml"
REGISTRY="$REPO_ROOT/shell/modules/nexus/PageCompRegistry.qml"
INDEX="$REPO_ROOT/shell/modules/nexus/PageRowIndex.qml"
LOADER="$REPO_ROOT/shell/modules/ServiceLoader.qml"
SERVICE="$REPO_ROOT/shell/services/WindowRounding.qml"
BRIDGE_HPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingbridge.hpp"
BRIDGE_CPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingbridge.cpp"
CONFIG_HPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingconfig.hpp"
CONFIG_CPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingconfig.cpp"
SERVICES_CMAKE="$REPO_ROOT/shell/plugin/src/Caelestia/Services/CMakeLists.txt"
PLUGIN_CMAKE="$REPO_ROOT/shell/plugin/CMakeLists.txt"
BUILD_SHELL="$REPO_ROOT/scripts/08-build-shell.sh"
FETCH="$REPO_ROOT/scripts/fetch-dependencies.sh"
PINNED_LIB="$REPO_ROOT/scripts/lib/pinned-source.sh"
KWIN_EFFECT_LIB="$REPO_ROOT/scripts/lib/kwin-effect.sh"
KWIN_PATHS_LIB="$REPO_ROOT/scripts/lib/kwin-paths.sh"
REVISION="$REPO_ROOT/scripts/kde-rounded-corners-revision"
UNINSTALL="$REPO_ROOT/uninstall.sh"
DOCTOR="$REPO_ROOT/shell/scripts/doctor/checks/kde.py"

test_the_setting_lives_in_appearance_config_and_nexus() {
    local config page corners_page registry index loader

    config="$(cat "$CONFIG")"
    page="$(cat "$PAGE")"
    corners_page="$(cat "$CORNERS_PAGE")"
    registry="$(cat "$REGISTRY")"
    index="$(cat "$INDEX")"
    loader="$(cat "$LOADER")"

    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(bool, windowRounding, true)' \
        "window rounding is an appearance setting, on by default"
    assert_contains "$config" 'CONFIG_SUBOBJECT(AppearanceWindowCorners, windowCorners)' \
        "window corner rules live in an appearance sub-object"
    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(bool, outlineMaximize, false)' \
        "maximized window outline defaults off"
    assert_contains "$page" 'label: qsTr("Window Corners")' \
        "Appearance page links to Window Corners subpage"
    assert_contains "$page" 'onClicked: root.nState.openSubPage("windowCorners")' \
        "Appearance page opens the Window Corners subpage"
    assert_contains "$page" "Multiplies the shell and window corner rounding" \
        "the radius scale text mentions window corners"
    assert_contains "$corners_page" 'reset: ({ node: GlobalConfig.appearance, setting: "windowRounding" })' \
        "the toggle can be reset with the rest of the appearance settings"
    assert_contains "$corners_page" 'text: qsTr("Rounded window corners")' \
        "Window Corners page exposes the main toggle"
    assert_contains "$corners_page" 'GlobalConfig.appearance.windowRounding = checked' \
        "toggling it writes the setting"
    assert_contains "$corners_page" 'enabled: WindowRounding.available' \
        "the toggle is disabled when the effect is unavailable"
    assert_contains "$registry" 'key: "windowCorners"' \
        "the subpage is registered in PageCompRegistry"
    assert_contains "$registry" 'WindowCornersPage {}' \
        "the subpage instantiates WindowCornersPage"
    assert_contains "$index" 'label: qsTr("Rounded window corners")' \
        "the setting is searchable"
    assert_contains "$index" 'label: qsTr("Window Corners")' \
        "the Window Corners link row is searchable"
    assert_contains "$loader" 'WindowRounding;' \
        "the service is created when the shell starts"
}

test_the_service_follows_the_applied_palette_and_rounding_scale() {
    local service

    service="$(cat "$SERVICE")"

    assert_contains "$service" 'Colours.current.m3primary' \
        "the active outline uses the accent from the applied palette"
    assert_contains "$service" 'Colours.current.m3outlineVariant' \
        "the inactive outline uses the outline variant from the applied palette"
    assert_not_contains "$service" 'Colours.palette.' \
        "previews must not change the desktop's window outline"
    assert_contains "$service" 'GlobalConfig.appearance.rounding.largeIncreased' \
        "the radius follows the existing corner radius scale"
    assert_contains "$service" 'Colours.schemeLoaded' \
        "the service waits for the scheme before applying"
    assert_contains "$service" 'onSchemeApplied' \
        "a scheme change reapplies the outline colors"
    assert_contains "$service" 'WindowRoundingBridge.apply' \
        "the bridge owns the kwinrc and Darkly writes"
    assert_contains "$service" 'WindowRoundingBridge.failed' \
        "failure comes from the bridge instead of being inferred in QML"
    assert_not_contains "$service" 'appliedSignature' \
        "QML does not keep a duplicate copy of the bridge's applied state"
}

test_the_bridge_owns_the_expected_kwin_and_darkly_settings() {
    local cpp hpp config_cpp config_hpp cmake plugin_cmake

    cpp="$(cat "$BRIDGE_CPP")"
    hpp="$(cat "$BRIDGE_HPP")"
    config_cpp="$(cat "$CONFIG_CPP")"
    config_hpp="$(cat "$CONFIG_HPP")"
    cmake="$(cat "$SERVICES_CMAKE")"
    plugin_cmake="$(cat "$PLUGIN_CMAKE")"

    assert_contains "$config_cpp" 'kwin4_effect_shapecornersEnabled' "the plugin enabled key is managed"
    assert_contains "$config_cpp" 'QStringLiteral("Round-Corners")' "the effect config group is managed"
    assert_contains "$config_cpp" 'DisableRoundMaximize' "maximized windows stay rounded"
    assert_contains "$config_cpp" 'DisableOutlineMaximize' "maximized window outline is managed"
    assert_contains "$config_cpp" 'DisableRoundFullScreen' "fullscreen windows stay square"
    assert_contains "$config_cpp" 'UseNativeDecorationShadows' "native decoration shadows are kept"
    assert_contains "$config_cpp" 'OutlineColor' "the active outline is set"
    assert_contains "$config_cpp" 'InactiveOutlineColor' "the inactive outline is set"
    assert_contains "$config_cpp" 'SecondOutlineThickness' "the extra default outlines are disabled"
    assert_contains "$config_cpp" 'OuterOutlineThickness' "the outer default outline is disabled"
    assert_contains "$config_cpp" 'QStringLiteral("darklyrc")' "Darkly's rounding is managed too"
    assert_contains "$config_cpp" 'RoundedCorners' "Darkly's corner mask is toggled"
    assert_contains "$config_cpp" 'window-rounding-darkly' "Darkly's previous value is saved"
    assert_contains "$config_cpp" 'x86_64-linux-gnu' "multiarch plugin paths are searched"
    assert_contains "$config_cpp" 'QLibraryInfo::path' "the runtime Qt plugin directory is searched first"
    assert_contains "$config_hpp" 'saveDarklyOriginal' "the Darkly state save reports failure"
    assert_contains "$cpp" 'unloadEffect' "disabling unloads the effect"
    assert_contains "$cpp" 'loadEffect' "enabling loads the effect"
    assert_contains "$cpp" 'reconfigureEffect' "color changes reconfigure the effect"
    assert_contains "$cpp" 'QDBusPendingCallWatcher' "the D-Bus calls are asynchronous"
    assert_contains "$hpp" 'QML_ELEMENT' "the bridge is exposed to QML"
    assert_contains "$hpp" 'Q_PROPERTY(bool failed' "the bridge reports load failures explicitly"
    assert_contains "$cmake" 'windowroundingconfig.cpp' "the configuration helper is compiled"
    assert_contains "$cmake" 'windowroundingbridge.cpp' "the bridge is compiled into the services module"
    assert_contains "$cmake" 'window-rounding-bridge' "the bridge has a C++ test"
    assert_contains "$plugin_cmake" 'CAELESTIA_BUILD_WINDOW_ROUNDING_TESTS' "the test can be turned on"
}

test_the_effect_source_is_pinned_and_built_per_kwin_version() {
    local fetch pinned build_shell kwin_effect kwin_paths arch debian fedora ci_steps release

    fetch="$(cat "$FETCH")"
    pinned="$(cat "$PINNED_LIB")"
    build_shell="$(cat "$BUILD_SHELL")"
    kwin_effect="$(cat "$KWIN_EFFECT_LIB")"
    kwin_paths="$(cat "$KWIN_PATHS_LIB")"
    arch="$(cat "$REPO_ROOT/installer/distro/arch/packages.sh")"
    debian="$(cat "$REPO_ROOT/installer/distro/debian/packages.sh")"
    fedora="$(cat "$REPO_ROOT/installer/distro/fedora/packages.sh")"
    ci_steps="$(cat "$REPO_ROOT/.github/scripts/run_installer_steps.py")"
    release="$(cat "$REPO_ROOT/.github/workflows/release-build.yml")"

    assert_file_matches "$REVISION" '^[0-9a-f]{40}$' "the rounded corners source is pinned to one commit"
    assert_contains "$fetch" 'kde-rounded-corners-revision' "the fetch command reads the revision"
    assert_contains "$fetch" 'KDE-Rounded-Corners.git' "the fetch command names the upstream repository"
    assert_contains "$fetch" 'CAELESTIA_FETCH_KWIN_EFFECTS' \
        "the optional effect fetch can be skipped"
    assert_contains "$release" 'CAELESTIA_FETCH_KWIN_EFFECTS: "0"' \
        "the release shell build does not fetch an effect it never installs"
    assert_contains "$pinned" 'fetch_pinned_git_source' "both dependencies share the pinned fetch helper"
    assert_contains "$build_shell" 'kwin4_effect_shapecorners.so' "the build script installs the effect plugin"
    assert_contains "$build_shell" 'usr/share/kwin/shaders/shapecorners.frag' \
        "the build script stages the effect shaders KWin loads at runtime"
    assert_contains "$build_shell" 'kwin4_effect_shapecornersEnabled false' \
        "a failed build leaves KWin pointing at nothing"
    assert_contains "$kwin_effect" 'KWin version changed' \
        "a KWin update invalidates the effect build cache"
    assert_contains "$kwin_paths" 'x86_64-linux-gnu' "the shared plugin paths include multiarch layouts"
    assert_contains "$kwin_paths" 'qtpaths6' "the shared plugin paths ask Qt where its plugins live"
    assert_contains "$build_shell" 'rc_restore_darkly_rounding' \
        "the fallback restores Darkly's rounding"
    assert_contains "$arch" 'vulkan-headers' "Arch gets the build dependency the KWin headers need"
    assert_contains "$debian" 'libkf6kcmutils-dev' "Debian gets the KCMUtils development package"
    assert_contains "$fedora" 'kf6-kcmutils-devel' "Fedora gets the KCMUtils development package"
    assert_contains "$ci_steps" 'kwin4_effect_shapecorners' \
        "dependency CI tolerates the optional effect build"
}

test_uninstall_and_doctor_clean_up_the_effect() {
    local uninstall backup theme_backup state doctor

    uninstall="$(cat "$UNINSTALL")"
    backup="$(cat "$REPO_ROOT/scripts/lib/kde-backup.sh")"
    theme_backup="$(cat "$REPO_ROOT/scripts/00-backup-themes.sh")"
    state="$(cat "$REPO_ROOT/scripts/lib/uninstall-state.sh")"
    doctor="$(cat "$DOCTOR")"

    assert_contains "$uninstall" 'kwin4_effect_shapecornersEnabled' "uninstall disables the effect"
    assert_contains "$uninstall" 'unloadEffect kwin4_effect_shapecorners' "uninstall unloads it"
    assert_contains "$uninstall" 'kwin_remove_config_group kwinrc "Round-Corners"' \
        "uninstall removes the whole effect group without a hardcoded key list"
    assert_contains "$uninstall" 'DARKLY_ROUNDING_STATE' "uninstall restores Darkly's rounding"
    assert_contains "$uninstall" 'kwin_plugin_roots' "uninstall searches every Qt plugin layout"
    assert_contains "$uninstall" 'kwin4_effect_shapecorners.so' "uninstall removes the effect binary"
    assert_contains "$uninstall" 'kwin_shapecorners_config.so' "uninstall removes the KCM binary"
    assert_contains "$uninstall" 'shapecorners.frag' "uninstall removes the effect shaders"
    assert_contains "$backup" 'darklyrc' "darklyrc is part of the KDE backup"
    assert_contains "$theme_backup" '- darklyrc' "and part of the konsave snapshot"
    assert_contains "$state" 'kwin4_effect_shapecornersEnabled' \
        "a snapshot from an installed desktop is recognized as themed"
    assert_contains "$doctor" 'kde.rounded-corners' "the doctor checks the effect"
    assert_contains "$doctor" '_kwin_plugin_dirs' "the doctor searches every Qt plugin layout"
    assert_contains "$doctor" 'x86_64-linux-gnu' "the doctor knows multiarch plugin paths"
    assert_contains "$doctor" '#326-rounded-window-corners-stop-after-a-kde-update' \
        "the doctor links the troubleshooting section"
    assert_file_contains "$REPO_ROOT/docs/TROUBLESHOOTING.md" '### 3.26 Rounded Window Corners Stop After a KDE Update' \
        "the troubleshooting entry exists"
    assert_file_contains "$REPO_ROOT/docs/architecture/kwin_port_architecture.md" 'kwin4_effect_shapecorners' \
        "the architecture docs describe the second compiled effect"
}

test_uninstall_removes_every_key_in_the_effect_group() {
    local dir log lib out
    dir="$(new_tmpdir)"
    lib="$REPO_ROOT/scripts/lib/kwin-paths.sh"
    log="$dir/kwrite.log"
    stub_bin "$dir/stubs" kreadconfig6 "cat <<'EOF'
Group: Desktops
  Number: 5

Group: Round-Corners
  Size: 20
  OutlineColor: 99,95,68
  DisableRoundMaximize: false

Group: Tiling
  Layout: 1
EOF"
    stub_bin "$dir/stubs" kwriteconfig6 "printf '%s\n' \"\$*\" >> '$log'"

    PATH="$dir/stubs:$PATH" bash -c "
set -euo pipefail
source '$lib'
kwin_remove_config_group kwinrc Round-Corners
"
    out="$(cat "$log" 2>/dev/null || true)"
    assert_contains "$out" '--group Round-Corners --key Size --delete' "the radius key is removed"
    assert_contains "$out" '--group Round-Corners --key OutlineColor --delete' "the outline color key is removed"
    assert_contains "$out" '--group Round-Corners --key DisableRoundMaximize --delete' \
        "the maximize key is removed"
    assert_not_contains "$out" '--key Number' "keys from other groups are left alone"
    assert_not_contains "$out" '--key Layout' "later groups are parsed correctly"
}

test_appearance_page_opens_shapecorners_settings_dialog() {
    local launch corners_page
    launch="$(cat "$REPO_ROOT/shell/utils/Launch.qml")"
    corners_page="$(cat "$CORNERS_PAGE")"

    assert_contains "$launch" 'function isValidKcmName' "effect KCM helper validates module names"
    assert_contains "$launch" 'arm-linux-gnueabihf/qt6/plugins' "effect KCM lookup covers Debian armhf plugin dir"
    assert_contains "$launch" 'root.exec(["kcmshell6", `kwin/effects/configs/${name}`])' \
        "effectKcm launches the KWin effect settings module via kcmshell6"
    assert_contains "$corners_page" 'WindowRounding.available && Launch.effectKcmAvailable("kwin_shapecorners_config")' \
        "row availability reacts to WindowRounding.available changes"
    assert_contains "$corners_page" 'onClicked: Launch.effectKcm("kwin_shapecorners_config")' \
        "row opens the ShapeCorners settings dialog directly"
}

run_tests
