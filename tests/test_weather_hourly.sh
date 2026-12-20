#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAB="$REPO_ROOT/shell/modules/dashboard/WeatherTab.qml"
WEATHER="$REPO_ROOT/shell/services/Weather.qml"

test_the_hourly_forecast_comes_from_the_weather_service() {
    assert_file_contains "$TAB" 'Weather.hourlyForecast ?? []' "the tab reads the hours the service already fetched"
    assert_file_contains "$TAB" 'parseTime(h.timestamp).getTime() >= now - 30 * 60000' \
        "hours that have gone stale since the last fetch are dropped"
    assert_file_contains "$TAB" 'nowMinute' "a minute tick keeps the times current between refetches"
    assert_file_contains "$WEATHER" 'property var hourlyForecast' "the service is where the hours live"
}

test_the_day_summary_and_the_notes_are_built_from_fetched_data() {
    assert_file_contains "$TAB" 'function summary(): string' "there is a one-line summary of the day"
    assert_file_contains "$TAB" 'function rainChance(): int' "the rain chance is the next few hours, not one"
    assert_file_contains "$TAB" 'function windNote(): string' "wind gets its Beaufort name"
    assert_file_contains "$TAB" 'function humidityNote(): string' "humidity gets a plain word"
    assert_file_contains "$TAB" 'function feelsLikeNote(): string' "feels-like says how far off it is"
    assert_file_contains "$TAB" 'Weather.formatTemp(' "temperatures go through the one formatter"
}

test_wind_follows_the_unit_that_is_actually_shown() {
    assert_file_contains "$TAB" 'Units.toTemperature(0, GlobalConfig.services.weatherUnit)' \
        "the wind unit follows the resolved temperature unit"
    assert_file_not_contains "$TAB" 'GlobalConfig.services.weatherUnits' \
        "the unresolved setting would leave an Auto user on km/h while showing Fahrenheit"
}

test_the_strip_starts_collapsed_and_can_be_opened() {
    assert_file_contains "$TAB" 'readonly property bool startCollapsed: true' "collapsed by default, so the tab opens short"
    assert_file_contains "$TAB" 'property bool hourlyExpanded: !startCollapsed' "and the toggle follows it"
    assert_file_contains "$TAB" 'StyledClippingRect {' "collapsing clips the strip instead of squashing it"
    assert_file_contains "$TAB" 'nowIndex: root.firstIsNow ? 0 : -1' "the current hour is marked on the strip"
}

test_the_tab_speaks_the_shells_language() {
    assert_file_not_contains "$TAB" 'Caelestia.I18n' "this fork has no separate i18n module"
    assert_file_not_contains "$TAB" 'Tr.tr' "so strings go through qsTr"
    assert_file_contains "$TAB" 'Time.locale' "dates follow the shell language"
    assert_file_contains "$TAB" 'Time.longDateFormat' "the day's date is the shell's long pattern"
}

run_tests
