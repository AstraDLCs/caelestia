#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
POLICY="$REPO_ROOT/shell/services/skwdrenderer.js"
WALLPAPERS="$REPO_ROOT/shell/services/Wallpapers.qml"

have_node() {
    command -v node >/dev/null 2>&1
}

decide_js() { check_js "$1" "$POLICY" Policy "$2"; }

test_the_watchdog_reads_only_the_external_engine() {
    have_node || { skip_test "node is not installed"; return 0; }
    decide_js "an engine the shell paints itself must not be watched" '
assert.strictEqual(Policy.decide({ external: false, rendererSeen: false, misses: 5, repairing: false, attempts: 0, lastRepairAt: 0, now: 1e6 }), "idle");
assert.strictEqual(Policy.decide({ external: true, rendererSeen: true, misses: 4, repairing: false, attempts: 3, lastRepairAt: 0, now: 1e6 }), "reset");'
}

test_one_empty_poll_is_not_an_outage() {
    have_node || { skip_test "node is not installed"; return 0; }
    decide_js "the first empty poll must not repair" '
const state = { external: true, rendererSeen: false, repairing: false, attempts: 0, lastRepairAt: 0, now: 1e6 };
assert.strictEqual(Policy.decide(Object.assign({}, state, { misses: 0 })), "count");
assert.strictEqual(Policy.decide(Object.assign({}, state, { misses: 1 })), "count");
assert.strictEqual(Policy.decide(Object.assign({}, state, { misses: Policy.MISSES_BEFORE_REPAIR })), "repair");'
}

test_a_repair_in_flight_is_not_restarted() {
    have_node || { skip_test "node is not installed"; return 0; }
    decide_js "a repair already running must block another" '
const state = { external: true, rendererSeen: false, repairing: true, attempts: 1, lastRepairAt: 0, now: 1e6 };
assert.strictEqual(Policy.decide(Object.assign({}, state, { misses: 9 })), "wait");'
}

test_a_failed_repair_backs_off_instead_of_looping() {
    have_node || { skip_test "node is not installed"; return 0; }
    decide_js "repairs must not repeat every poll when they do not stick" '
const base = { external: true, rendererSeen: false, repairing: false, misses: 9 };
const now = 10 * 60 * 1000;
// First repair is immediate.
assert.strictEqual(Policy.decide(Object.assign({}, base, { attempts: 0, lastRepairAt: 0, now })), "repair");
// A second attempt waits a minute.
assert.strictEqual(Policy.decide(Object.assign({}, base, { attempts: 1, lastRepairAt: now - 30 * 1000, now })), "wait");
assert.strictEqual(Policy.decide(Object.assign({}, base, { attempts: 1, lastRepairAt: now - 61 * 1000, now })), "repair");
// The wait doubles, and stops doubling at ten minutes.
assert.strictEqual(Policy.cooldownFor(1), 60000);
assert.strictEqual(Policy.cooldownFor(2), 120000);
assert.strictEqual(Policy.cooldownFor(3), 240000);
assert.strictEqual(Policy.cooldownFor(9), 600000);
assert.strictEqual(Policy.cooldownFor(40), 600000);'
}

test_the_shell_watches_the_renderer_and_re_applies_through_the_daemon() {
    local qml
    qml="$(cat "$WALLPAPERS")"

    assert_contains "$qml" 'import "skwdrenderer.js" as SkwdRenderer' \
        "the watchdog policy should live in its own module"
    assert_contains "$qml" '"pgrep", "-x", "skwd-wall-(vk|still|scene|draw)"' \
        "every renderer the daemon starts must be watched"
    assert_contains "$qml" 'skwd-helm apply "$1"' \
        "a missing renderer is repaired by asking the daemon to apply again"
    assert_contains "$qml" 'exec skwd-wall-v2 apply "$1"' \
        "a source build ships the same verb in skwd-wall-v2"
    assert_contains "$qml" '"--", root.actualCurrent' \
        "the wallpaper the daemon is asked for must be the one on screen"
    assert_contains "$qml" 'running: root.externalEngine' \
        "the watchdog must only run while the external engine owns the desktop"
    assert_contains "$qml" 'triggeredOnStart: true' \
        "an outage at shell start must be caught without waiting a full interval"
    assert_contains "$qml" 'repeat: true' \
        "the watchdog must keep checking, not look once"
    assert_contains "$qml" 'root.hasSkwd && root.actualCurrent !== "" && !GlobalConfig.background.wallpaperEnabled' \
        "the watchdog must idle when the shell paints the wallpaper itself"
    assert_contains "$qml" 'Logger.log("[wallpapers] the external wallpaper renderer is gone, re-applying")' \
        "a repair must be visible in the log"
    assert_contains "$qml" 'if (code === 127)' \
        "the control client's exit code cannot be trusted to mean the repair failed"
}

run_tests
