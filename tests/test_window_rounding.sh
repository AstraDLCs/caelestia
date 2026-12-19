#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$REPO_ROOT/shell/plugin/src/Caelestia/Config/appearanceconfig.hpp"
PAGE="$REPO_ROOT/shell/modules/nexus/pages/wallandstyle/AppearancePage.qml"
INDEX="$REPO_ROOT/shell/modules/nexus/PageRowIndex.qml"
LOADER="$REPO_ROOT/shell/modules/ServiceLoader.qml"
SERVICE="$REPO_ROOT/shell/services/WindowRounding.qml"
BRIDGE_HPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingbridge.hpp"
BRIDGE_CPP="$REPO_ROOT/shell/plugin/src/Caelestia/Services/windowroundingbridge.cpp"
SERVICES_CMAKE="$REPO_ROOT/shell/plugin/src/Caelestia/Services/CMakeLists.txt"
PLUGIN_CMAKE="$REPO_ROOT/shell/plugin/CMakeLists.txt"
BUILD_SHELL="$REPO_ROOT/scripts/08-build-shell.sh"
FETCH="$REPO_ROOT/scripts/fetch-dependencies.sh"
PINNED_LIB="$REPO_ROOT/scripts/lib/pinned-source.sh"
REVISION="$REPO_ROOT/scripts/kde-rounded-corners-revision"
UNINSTALL="$REPO_ROOT/uninstall.sh"
DOCTOR="$REPO_ROOT/shell/scripts/doctor/checks/kde.py"

test_the_setting_lives_in_appearance_config_and_nexus() {
    local config page index loader

    config="$(cat "$CONFIG")"
    page="$(cat "$PAGE")"
    index="$(cat "$INDEX")"
    loader="$(cat "$LOADER")"

    assert_contains "$config" 'CONFIG_GLOBAL_PROPERTY(bool, windowRounding, true)' \
        "window rounding is an appearance setting, on by default"
    assert_contains "$page" 'reset: ({ node: GlobalConfig.appearance, setting: "windowRounding" })' \
        "the toggle can be reset with the rest of the appearance settings"
    assert_contains "$page" 'text: qsTr("Rounded window corners")' \
        "Nexus exposes the toggle"
    assert_contains "$page" 'GlobalConfig.appearance.windowRounding = checked' \
        "toggling it writes the setting"
    assert_contains "$page" 'enabled: WindowRounding.available' \
        "the toggle is disabled when the effect is unavailable"
    assert_contains "$page" "Multiplies the shell and window corner rounding" \
        "the radius scale text mentions window corners"
    assert_contains "$index" 'label: qsTr("Rounded window corners")' \
        "the setting is searchable"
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
}

test_the_bridge_owns_the_expected_kwin_and_darkly_settings() {
    local cpp hpp cmake plugin_cmake

    cpp="$(cat "$BRIDGE_CPP")"
    hpp="$(cat "$BRIDGE_HPP")"
    cmake="$(cat "$SERVICES_CMAKE")"
    plugin_cmake="$(cat "$PLUGIN_CMAKE")"

    assert_contains "$cpp" 'kwin4_effect_shapecornersEnabled' "the plugin enabled key is managed"
    assert_contains "$cpp" 'QStringLiteral("Round-Corners")' "the effect config group is managed"
    assert_contains "$cpp" 'DisableRoundMaximize' "maximized windows stay rounded"
    assert_contains "$cpp" 'DisableRoundFullScreen' "fullscreen windows stay square"
    assert_contains "$cpp" 'UseNativeDecorationShadows' "native decoration shadows are kept"
    assert_contains "$cpp" 'OutlineColor' "the active outline is set"
    assert_contains "$cpp" 'InactiveOutlineColor' "the inactive outline is set"
    assert_contains "$cpp" 'SecondOutlineThickness' "the extra default outlines are disabled"
    assert_contains "$cpp" 'OuterOutlineThickness' "the outer default outline is disabled"
    assert_contains "$cpp" 'unloadEffect' "disabling unloads the effect"
    assert_contains "$cpp" 'loadEffect' "enabling loads the effect"
    assert_contains "$cpp" 'reconfigureEffect' "color changes reconfigure the effect"
    assert_contains "$cpp" 'QStringLiteral("darklyrc")' "Darkly's rounding is managed too"
    assert_contains "$cpp" 'RoundedCorners' "Darkly's corner mask is toggled"
    assert_contains "$cpp" 'window-rounding-darkly' "Darkly's previous value is saved"
    assert_contains "$hpp" 'QML_ELEMENT' "the bridge is exposed to QML"
    assert_contains "$cmake" 'windowroundingbridge.cpp' "the bridge is compiled into the services module"
    assert_contains "$cmake" 'window-rounding-bridge' "the bridge has a C++ test"
    assert_contains "$plugin_cmake" 'CAELESTIA_BUILD_WINDOW_ROUNDING_TESTS' "the test can be turned on"
}

test_the_effect_source_is_pinned_and_built_per_kwin_version() {
    local fetch pinned build_shell arch debian fedora ci_steps

    fetch="$(cat "$FETCH")"
    pinned="$(cat "$PINNED_LIB")"
    build_shell="$(cat "$BUILD_SHELL")"
    arch="$(cat "$REPO_ROOT/installer/distro/arch/packages.sh")"
    debian="$(cat "$REPO_ROOT/installer/distro/debian/packages.sh")"
    fedora="$(cat "$REPO_ROOT/installer/distro/fedora/packages.sh")"
    ci_steps="$(cat "$REPO_ROOT/.github/scripts/run_installer_steps.py")"

    assert_file_matches "$REVISION" '^[0-9a-f]{40}$' "the rounded corners source is pinned to one commit"
    assert_contains "$fetch" 'kde-rounded-corners-revision' "the fetch command reads the revision"
    assert_contains "$fetch" 'KDE-Rounded-Corners.git' "the fetch command names the upstream repository"
    assert_contains "$pinned" 'fetch_pinned_git_source' "both dependencies share the pinned fetch helper"
    assert_contains "$build_shell" 'kwin4_effect_shapecorners.so' "the build script installs the effect plugin"
    assert_contains "$build_shell" 'usr/share/kwin/shaders/shapecorners.frag' \
        "the build script stages the effect shaders KWin loads at runtime"
    assert_contains "$build_shell" 'kwin4_effect_shapecornersEnabled false' \
        "a failed build leaves KWin pointing at nothing"
    assert_contains "$build_shell" 'KWin version changed' \
        "a KWin update invalidates the effect build cache"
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
    assert_contains "$uninstall" 'Round-Corners' "uninstall removes the owned effect settings"
    assert_contains "$uninstall" 'DARKLY_ROUNDING_STATE' "uninstall restores Darkly's rounding"
    assert_contains "$uninstall" 'kwin4_effect_shapecorners.so' "uninstall removes the effect binary"
    assert_contains "$uninstall" 'kwin_shapecorners_config.so' "uninstall removes the KCM binary"
    assert_contains "$uninstall" 'shapecorners.frag' "uninstall removes the effect shaders"
    assert_contains "$backup" 'darklyrc' "darklyrc is part of the KDE backup"
    assert_contains "$theme_backup" '- darklyrc' "and part of the konsave snapshot"
    assert_contains "$state" 'kwin4_effect_shapecornersEnabled' \
        "a snapshot from an installed desktop is recognized as themed"
    assert_contains "$doctor" 'kde.rounded-corners' "the doctor checks the effect"
    assert_contains "$doctor" '#326-rounded-window-corners-stop-after-a-kde-update' \
        "the doctor links the troubleshooting section"
    assert_file_contains "$REPO_ROOT/docs/TROUBLESHOOTING.md" '### 3.26 Rounded Window Corners Stop After a KDE Update' \
        "the troubleshooting entry exists"
    assert_file_contains "$REPO_ROOT/docs/architecture/kwin_port_architecture.md" 'kwin4_effect_shapecorners' \
        "the architecture docs describe the second compiled effect"
}

run_tests
