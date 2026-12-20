#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RECORD="$REPO_ROOT/src/bin/caelestia-record"
RECORDER_QML="$REPO_ROOT/shell/services/Recorder.qml"
CAPTURE_CARD="$REPO_ROOT/shell/modules/utilities/cards/CaptureCard.qml"

test_record_refuses_to_start_while_another_recorder_runs() {
    local tmp bin status=0
    tmp="$(new_tmpdir)"
    bin="$tmp/bin"
    mkdir -p "$tmp/runtime"
    stub_bin "$bin" install 'mkdir -p "${@: -1}"'
    stub_bin "$bin" pgrep 'printf "4242\n"; exit 0'
    stub_bin "$bin" systemctl 'exit 0'
    stub_bin "$bin" notify-send "printf '%s\n' \"\$*\" >> '$tmp/notified'"
    recording_stub "$bin" gpu-screen-recorder "$tmp/launched"

    PATH="$bin:$PATH" \
        STATE_DIR="$tmp/state" \
        XDG_RUNTIME_DIR="$tmp/runtime" \
        CAELESTIA_RECORDINGS_DIR="$tmp/recs" \
        RECORDER="gpu-screen-recorder" \
        bash "$RECORD" start >/dev/null 2>&1 || status=$?

    assert_status 1 "$status" "starting while another gpu-screen-recorder runs is refused"
    assert_file_contains "$tmp/notified" "already running" "the refusal says why"
    assert_file_missing "$tmp/launched" "no second gpu-screen-recorder is launched"
    assert_file_missing "$tmp/state/recorder.lock" "a refused start leaves no lock behind"
    assert_file_missing "$tmp/state/current_recording_path" "a refused start does not claim a recording file"
}

test_the_shell_tells_its_own_recording_from_a_foreign_recorder() {
    local qml capture
    qml="$(cat "$RECORDER_QML")"
    capture="$(cat "$CAPTURE_CARD")"

    assert_contains "$qml" 'caelestia-gsr.sock' \
        "only caelestia-record's own recording carries its IPC socket argument"
    assert_contains "$qml" 'root.blocked = (code === 2)' \
        "an external gpu-screen-recorder blocks new recordings instead of reading as a live one"
    assert_contains "$qml" 'if (root.blocked)' \
        "start requests are dropped while another recorder holds the capture session"
    assert_contains "$capture" 'disabled: Recorder.blocked' \
        "the record button is disabled while another recorder is running"
}

run_tests
