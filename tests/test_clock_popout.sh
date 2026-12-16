#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHELL_DIR="$REPO_ROOT/shell"
CHRONO="$SHELL_DIR/services/Chrono.qml"
CONTENT="$SHELL_DIR/modules/bar/popouts/Content.qml"
WRAPPER="$SHELL_DIR/modules/bar/popouts/Wrapper.qml"
CLOCK="$SHELL_DIR/modules/bar/components/Clock.qml"
POPOUT_DIR="$SHELL_DIR/modules/bar/popouts/clock"
CALENDAR="$POPOUT_DIR/CalendarPage.qml"
AI="$SHELL_DIR/modules/sidebar/AiAssistant.qml"
CONFIG="$SHELL_DIR/plugin/src/Caelestia/Config/keybindsdefaults.hpp"

test_the_popout_pages_exist() {
    local page
    for page in ClockPopout CalendarPage TimerPage StopwatchPage WorldPage StatsPage Digits PlayButton; do
        assert_file_exists "$POPOUT_DIR/$page.qml"
    done
}

test_the_old_timer_is_gone() {
    assert_file_missing "$SHELL_DIR/services/Timers.qml"
    assert_file_missing "$SHELL_DIR/services/timers.js"
    assert_file_missing "$SHELL_DIR/modules/utilities/cards/TimersCard.qml"
    assert_file_missing "$SHELL_DIR/modules/bar/popouts/CalendarPopout.qml"
    assert_file_not_contains "$AI" "Timers.start(" "the assistant must not reach for the removed service"
    assert_file_not_contains "$CONTENT" "CalendarPopout" "the clock popout is the only calendar now"
}

test_a_timer_is_stored_as_the_moment_it_ends() {
    assert_file_contains "$CHRONO" 'property real timerEnd' "the timer keeps its deadline"
    assert_file_contains "$CHRONO" 'timerEnd = now + (timerPaused ? timerPausedLeft : timerDuration)' \
        "and resumes from what it had left when it was paused"
    assert_file_contains "$CHRONO" 'path: `${Paths.state}/chrono.json`' "beside the other state the shell keeps"
}

test_the_popout_is_wired_once() {
    local content
    content="$(cat "$CONTENT")"

    assert_contains "$content" 'import "./clock"' "the pages are imported as a group"
    assert_contains "$content" 'popoutSource: "clock/ClockPopout.qml"' "the clock popout answers the clock's name"
    assert_file_contains "$WRAPPER" 'Countdowns.composing' \
        "typing a countdown or a city has to get the popout the keyboard"
}

test_a_finished_timer_speaks_through_the_shell() {
    assert_file_contains "$CHRONO" 'Notifs.addShellNotification({' \
        "completion goes through the shell's own notifications, so it respects DND"
    assert_file_contains "$CHRONO" 'materialIcon: "timer"' "with a timer icon"
    assert_file_contains "$CHRONO" 'Audio.playSystemSound(GlobalConfig.services.timerAlarmSound' \
        "and the sound configured in Nexus"
}

test_the_bar_clock_becomes_the_countdown() {
    assert_file_contains "$CLOCK" 'Chrono.timerActive || Chrono.timerFinished' \
        "a running timer takes the clock over"
    assert_file_contains "$CLOCK" 'Chrono.togglePause()' "middle-click pauses or dismisses it"
    assert_file_contains "$CLOCK" 'Chrono.swStarted' "the stopwatch shows there too"
}

test_the_selected_stopwatch_tab_keeps_its_outline() {
    assert_file_contains "$POPOUT_DIR/ClockPopout.qml" 'fillable: false' \
        "the picked Stopwatch tab has to stay outlined"
}

test_the_assistant_sets_a_real_timer() {
    assert_file_contains "$AI" 'Chrono.startFor(secs + "s", msg);' \
        "a timer the assistant sets is the one the popout shows"
}

test_the_calendar_keeps_the_event_agenda() {
    assert_file_contains "$CALENDAR" 'CalendarEvents.eventsOn(root.selectedDate)' \
        "the day picked in the grid drives the agenda"
    assert_file_contains "$CALENDAR" 'Countdowns.add(' "and a day can still start a countdown"
    assert_file_contains "$CALENDAR" 'Holidays.ensureYear(year)' "with public holidays marked"
}

test_the_shortcuts_are_registered() {
    local name
    for name in clockCalendar clockTimer clockFocus clockStopwatch clockWorld focusToggle clockPause; do
        assert_file_contains "$CHRONO" "name: \"$name\"" "the shortcut is declared"
        assert_file_contains "$CONFIG" "QStringLiteral(\"$name\")" "and has a keybind the user can set"
    done
}

run_tests
