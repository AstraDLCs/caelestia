#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GENERAL_CONFIG="$REPO_ROOT/shell/plugin/src/Caelestia/Config/generalconfig.hpp"
SHORTCUTS="$REPO_ROOT/shell/modules/Shortcuts.qml"
MIGRATIONS="$REPO_ROOT/shell/services/ConfigMigrations.qml"
APPS_PAGE="$REPO_ROOT/shell/modules/nexus/pages/AppsPage.qml"

test_the_browser_default_is_plain_xdg_open() {
    assert_file_contains "$GENERAL_CONFIG" \
        'CONFIG_GLOBAL_PROPERTY(QStringList, browser, QStringList({ u"xdg-open"_s }))' \
        "the browser command must be xdg-open with no KIO-unreadable about:blank argument"
    assert_not_contains "$(cat "$GENERAL_CONFIG")" 'about:blank' \
        "about:blank must not be passed to xdg-open"
}

test_the_browser_shortcut_launches_the_configured_command() {
    local shortcuts
    shortcuts="$(cat "$SHORTCUTS")"

    assert_contains "$shortcuts" 'const browser = GlobalConfig.general.apps.browser;' \
        "the browser shortcut should read the configured command"
    assert_contains "$shortcuts" 'Launch.exec(browser.length > 0 ? [...browser] : ["firefox"]);' \
        "the configured command is launched, with firefox only as an empty-list fallback"
}

test_the_saved_about_blank_browser_is_migrated() {
    local migrations
    migrations="$(cat "$MIGRATIONS")"

    assert_contains "$migrations" 'function migrateBrowserDefault(): void' \
        "the old default needs a migration so an existing shell.json heals"
    assert_contains "$migrations" 'apps.browser = ["xdg-open"];' \
        "the migration should drop about:blank from the saved command"
    assert_contains "$migrations" 'root.migrateBrowserDefault();' \
        "the migration has to run at startup"
}

test_the_system_default_picker_still_means_bare_xdg_open() {
    local page
    page="$(cat "$APPS_PAGE")"

    assert_contains "$page" 'row.selected({ command: ["xdg-open"] });' \
        "picking System Default must still write a bare xdg-open command"
}

run_tests
