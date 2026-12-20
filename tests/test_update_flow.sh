#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLOW="$REPO_ROOT/shell/modules/nexus/common/updateFlow.js"

base() {
    printf '%s' '{
        now: 1700000000000,
        checking: false,
        checkFailed: false,
        hasUpdate: true,
        versionMode: true,
        latestDateMs: 1699000000000,
        holdDays: 0,
        deferredUntilMs: 0,
        deferredTarget: "",
        targetId: "v2.9.0",
        staged: false,
        progressIndex: 0,
        progressTotal: 0,
        progressAtMs: 0,
        handoff: "none",
        resultStatus: "",
        resultLogout: false,
        verifyStatus: "",
        security: false,
        offBranch: false,
        checkingEnabled: true,
        versionKnown: true
    }'
}

test_an_update_is_available_until_something_says_otherwise() {
    check_js "fresh check with an update is available" "$FLOW" "Flow" "
const flow = Flow.derive($(base));
assert.strictEqual(flow.phase, 'available');
assert.strictEqual(flow.urgency, 'normal');
assert.strictEqual(flow.canDefer, true);
"

    check_js "a failed check is unknown, not up to date" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { checkFailed: true, hasUpdate: false }));
assert.strictEqual(flow.phase, 'unknown');
assert.strictEqual(flow.canDefer, false, 'there is nothing to put off');
"

    check_js "nothing pending is idle" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { hasUpdate: false }));
assert.strictEqual(flow.phase, 'idle');
assert.strictEqual(flow.urgency, 'normal');
"

    check_js "a build off the channel says so instead of up to date" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { hasUpdate: false, offBranch: true }));
assert.strictEqual(flow.phase, 'local');
"

    check_js "a check that is switched off is its own state" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { hasUpdate: false, checkingEnabled: false }));
assert.strictEqual(flow.phase, 'checkingOff', 'the card offers the switch rather than an answer it does not have');
"

    check_js "an install that records no version says so" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { hasUpdate: false, versionKnown: false }));
assert.strictEqual(flow.phase, 'versionUnknown');
"

    check_js "a check in flight is checking" "$FLOW" "Flow" "
assert.strictEqual(Flow.derive(Object.assign($(base), { checking: true })).phase, 'checking');
"
}

test_the_hold_window_gates_a_release() {
    check_js "a release inside the hold is held" "$FLOW" "Flow" "
const input = Object.assign($(base), { holdDays: 2, latestDateMs: 1700000000000 - 86400000 });
const flow = Flow.derive(input);
assert.strictEqual(flow.phase, 'held');
assert.strictEqual(flow.heldUntilMs, 1700000000000 + 86400000);
assert.strictEqual(flow.canDefer, true, 'the reader can still choose it');
"

    check_js "a release past the hold is available" "$FLOW" "Flow" "
const input = Object.assign($(base), { holdDays: 2, latestDateMs: 1700000000000 - 3 * 86400000 });
assert.strictEqual(Flow.derive(input).phase, 'available');
"

    check_js "a security release skips the hold" "$FLOW" "Flow" "
const input = Object.assign($(base), { holdDays: 7, security: true, latestDateMs: 1700000000000 - 86400000 });
assert.strictEqual(Flow.derive(input).phase, 'available');
assert.strictEqual(Flow.derive(input).urgency, 'immediate');
"

    check_js "no hold configured means available" "$FLOW" "Flow" "
const input = Object.assign($(base), { holdDays: 0, latestDateMs: 1700000000000 - 1000 });
assert.strictEqual(Flow.derive(input).phase, 'available');
"
}

test_a_deferral_only_defers_the_target_it_named() {
    check_js "an active deferral for this target defers" "$FLOW" "Flow" "
const input = Object.assign($(base), { deferredUntilMs: 1700000000000 + 3600000, deferredTarget: 'v2.9.0' });
assert.strictEqual(Flow.derive(input).phase, 'deferred');
"

    check_js "a deferral for another target does not" "$FLOW" "Flow" "
const input = Object.assign($(base), { deferredUntilMs: 1700000000000 + 3600000, deferredTarget: 'v2.8.0' });
assert.strictEqual(Flow.derive(input).phase, 'available');
"

    check_js "an expired deferral does not" "$FLOW" "Flow" "
const input = Object.assign($(base), { deferredUntilMs: 1700000000000 - 1, deferredTarget: 'v2.9.0' });
assert.strictEqual(Flow.derive(input).phase, 'available');
"
}

test_the_run_reports_where_it_is() {
    check_js "a pending handoff is starting" "$FLOW" "Flow" "
const input = Object.assign($(base), { handoff: 'pending' });
assert.strictEqual(Flow.derive(input).phase, 'starting');
"

    check_js "a fresh stage is applying" "$FLOW" "Flow" "
const input = Object.assign($(base), { handoff: 'running', progressIndex: 3, progressTotal: 6, progressAtMs: 1700000000000 - 1000 });
const flow = Flow.derive(input);
assert.strictEqual(flow.phase, 'applying');
assert.strictEqual(flow.progressFraction, 0.5);
"

    check_js "a standalone stage record is applying too" "$FLOW" "Flow" "
const input = Object.assign($(base), { handoff: 'none', progressIndex: 1, progressTotal: 6, progressAtMs: 1700000000000 - 1000 });
assert.strictEqual(Flow.derive(input).phase, 'applying');
"

    check_js "a downloaded update is its own state" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { staged: true }));
assert.strictEqual(flow.phase, 'downloaded');
assert.strictEqual(flow.stages[0].state, 'done', 'the download is what already happened');
"
}

test_the_outcome_states_name_the_step_that_matters() {
    check_js "a finished update that needs a log out is its own phase" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { resultStatus: 'ok', resultLogout: true }));
assert.strictEqual(flow.phase, 'reload');
assert.strictEqual(flow.stages[2].state, 'active', 'the restart still has to happen');
"

    check_js "a finished update without logout is done" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { resultStatus: 'ok', resultLogout: false }));
assert.strictEqual(flow.phase, 'succeeded');
assert.strictEqual(flow.stages[2].state, 'done');
"

    check_js "a failure is a failure" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { resultStatus: 'failed' }));
assert.strictEqual(flow.phase, 'failed');
assert.strictEqual(flow.stages[1].state, 'failed', 'the install is the step that stopped');
"

    check_js "a failed self-check is a failure too" "$FLOW" "Flow" "
assert.strictEqual(Flow.derive(Object.assign($(base), { verifyStatus: 'failed' })).phase, 'failed');
"

    check_js "a rolled back run says so" "$FLOW" "Flow" "
const flow = Flow.derive(Object.assign($(base), { resultStatus: 'rolled-back', verifyStatus: 'failed' }));
assert.strictEqual(flow.phase, 'rolledback');
assert.strictEqual(flow.stages[1].state, 'failed');
"
}

run_tests
