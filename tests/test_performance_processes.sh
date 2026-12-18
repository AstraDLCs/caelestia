#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PERF="$REPO_ROOT/shell/modules/dashboard/performance"
SERVICES="$REPO_ROOT/shell/services"
NAMES_JS="$PERF/names.js"

PERF_SRC="$(cat "$REPO_ROOT/shell/modules/dashboard/Performance.qml")"
HERO_SRC="$(cat "$PERF/HeroCard.qml")"
PROCESS_CARD_SRC="$(cat "$PERF/ProcessCard.qml")"
NETWORK_SRC="$(cat "$PERF/NetworkCard.qml")"
MEMORY_SRC="$(cat "$PERF/MemoryCard.qml")"
BATTERY_SRC="$(cat "$PERF/BatteryTank.qml")"
PROCESS_READER_HPP="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Services/processreader.hpp")"
PROCESS_READER_CPP="$(cat "$REPO_ROOT/shell/plugin/src/Caelestia/Services/processreader.cpp")"
SWAP_SRC="$(cat "$SERVICES/SwapUsage.qml")"
HISTORY_SRC="$(cat "$SERVICES/UsageHistory.qml")"

test_hardware_names_drop_the_marketing_noise() {
    check_js "an AMD APU name keeps the model and drops the Radeon graphics" "$NAMES_JS" Names '
assert.strictEqual(Names.clean("AMD Ryzen 7 7840HS w/ Radeon 780M Graphics"), "AMD Ryzen 7 7840HS");'
    check_js "an Intel name drops the trademarks, the clock and the word CPU" "$NAMES_JS" Names '
assert.strictEqual(Names.clean("Intel(R) Core(TM) i7-8700 CPU @ 3.20GHz"), "Intel Core i7-8700");'
    check_js "a missing name stays missing" "$NAMES_JS" Names '
assert.strictEqual(Names.clean(""), "");'
}

test_only_the_users_own_processes_can_be_ended() {
    assert_contains "$PROCESS_CARD_SRC" 'disabled: !row.own' "a process the user does not own must not offer the button"
    assert_contains "$PROCESS_CARD_SRC" 'opacity: row.own ? 1 : 0' "the button is hidden for a process the user does not own"
    assert_contains "$PROCESS_READER_CPP" 'procStat.st_uid == uid' "ownership is the process uid against the shell user"
    assert_contains "$PROCESS_CARD_SRC" 'ProcessReader.kill(row.pid)' "the confirmed click sends the kill"
}

test_the_confirming_click_is_the_one_that_kills() {
    assert_contains "$PROCESS_CARD_SRC" 'icon: row.confirming ? "check" : "close"' "the first click only arms the kill"
    assert_contains "$PROCESS_CARD_SRC" 'root.confirmPid = row.pid;' "arming remembers which process it was"
}

test_processes_use_the_ticking_service_and_typed_model() {
    assert_contains "$PROCESS_READER_HPP" 'class ProcessReader : public TickingService' "the reader follows the canonical polling service pattern"
    assert_contains "$PROCESS_READER_HPP" 'Q_PROPERTY(QAbstractListModel* model READ model CONSTANT)' "the reader exposes a typed list model"
    assert_contains "$PROCESS_READER_CPP" '{ MemoryRole, "mem" }' "the model declares its row roles explicitly"
    assert_contains "$PROCESS_CARD_SRC" 'model: ProcessReader.model' "the card binds directly to the model"
    assert_contains "$PROCESS_CARD_SRC" 'ServiceRef {' "the card owns the service lifetime through a ServiceRef"
    if [[ -e "$SERVICES/ProcessList.qml" ]]; then
        fail "the old QML singleton timer duplicate must be removed"
    fi
}

test_the_process_share_is_scaled_to_the_whole_cpu() {
    assert_contains "$PROCESS_READER_HPP" 'Q_PROPERTY(int cores READ cores CONSTANT)' "the core count comes from the machine"
    assert_contains "$PROCESS_READER_CPP" 'const auto deltaTicks = static_cast<double>(ticks - prev->total);' "the share uses tick deltas"
    assert_contains "$PROCESS_READER_CPP" '/ elapsedSec / static_cast<double>(m_cores)' "the share is scaled to the whole CPU"
    assert_contains "$PROCESS_READER_CPP" 'prev->startTime == startTime' "pid reuse does not create bogus deltas"
}

test_processes_wait_for_a_baseline_and_do_not_hide_top() {
    assert_contains "$PROCESS_READER_CPP" 'resetBaseline();' "a fresh or resumed reader captures a baseline before measuring"
    assert_contains "$PROCESS_READER_CPP" 'm_sampleTimer.elapsed() > resetAfter' "an idle gap does not become a CPU measurement window"
    assert_not_contains "$PROCESS_READER_CPP" 'name == QStringLiteral("top")' "a user's top process must not be filtered out"
}

test_the_network_graph_rests_with_the_newest_point_on_the_edge() {
    assert_contains "$NETWORK_SRC" 'readonly property real restingSlideProgress: 1.0' "the graph has one explicit rest position"
    assert_contains "$NETWORK_SRC" 'slideAnim.to = sparkline.restingSlideProgress' "each slide lands at the rest position"
    assert_not_contains "$NETWORK_SRC" 'shifted + 1.0' "the slide must not preserve the old broken offset"
    assert_not_contains "$NETWORK_SRC" '0.25' "no leftover phase target offsets the newest sample"
}

test_history_is_recorded_before_the_tab_is_opened() {
    assert_contains "$HISTORY_SRC" 'readonly property bool active: background || refCount > 0' "history runs while only the background asks for it"
    assert_contains "$HISTORY_SRC" 'capacity: root.historyLength + 1' "the buffer holds one sample of slack for the slide"
    assert_contains "$PERF_SRC" 'Component.onCompleted: UsageHistory.refCount++' "an open tab keeps the history alive"
    assert_contains "$PERF_SRC" 'history: UsageHistory.cpu' "the CPU card draws the recorded history"
    assert_contains "$(cat "$REPO_ROOT/shell/shell.qml")" 'root._usageHistoryInit = UsageHistory;' "the history singleton must start recording at shell startup, before the tab opens"
}

test_the_cpu_ring_shows_temperature_and_the_bar_shows_history() {
    assert_contains "$HERO_SRC" 'value: root.hasTemp ? root.temperature / 100 : 0' "the ring shows temperature, and empties when the sensor is missing"
    assert_contains "$HERO_SRC" 'line1: root.history' "the old temperature bar is a usage sparkline"
    assert_contains "$HERO_SRC" 'smooth: true' "the CPU and GPU graphs must stay smooth instead of falling back to straight segments"
    assert_contains "$HERO_SRC" 'property real smoothMax: Math.max(root.history?.maximum ?? 0, 0.1)' "the CPU and GPU graphs scale to their own peak so normal usage is not a flat line"
    assert_contains "$HERO_SRC" 'maxValue: Math.max(root.smoothMax, root.history?.maximum ?? 0)' "the sparkline uses the scaled maximum without clipping a rising sample"
    assert_contains "$HERO_SRC" 'visible: root.hasTemp' "the thermometer hides when there is no sensor"
    assert_contains "$PERF_SRC" 'subLabel: Names.clean(Cpu.name)' "the CPU label drops the marketing noise"
}

test_the_graph_reports_its_own_scale() {
    assert_contains "$NETWORK_SRC" 'text: Units.formatBytes(sparkline.smoothMax, true)' "the network card shows the graph's current max"
}

test_swap_is_hidden_when_there_is_none() {
    assert_contains "$MEMORY_SRC" 'visible: SwapUsage.total > 0' "no swap means no swap line"
    assert_contains "$MEMORY_SRC" 'Component.onCompleted: SwapUsage.refCount++' "the swap reader only runs while the card is shown"
    assert_contains "$SWAP_SRC" 'path: "/proc/meminfo"' "swap comes from meminfo"
}

test_the_battery_reports_time_to_full_power_and_health() {
    assert_contains "$BATTERY_SRC" 'UPower.displayDevice.timeToFull' "a charging battery counts up to full"
    assert_contains "$BATTERY_SRC" 'visible: contents.watts > 0' "power draw hides when the battery does not report it"
    assert_contains "$BATTERY_SRC" 'visible: contents.health > 0' "battery health hides when it is not reported"
    assert_contains "$BATTERY_SRC" 'if (contents.charging && s === 0)' "charging only says so when there is no time to full"
}

run_tests
