#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AUDIO="$REPO_ROOT/shell/services/Audio.qml"

test_volume_feedback_is_not_an_app_stream() {
    local qml
    qml="$(cat "$AUDIO")"

    assert_contains "$qml" 'name === "libcanberra"' \
        "Plasma's transient volume feedback should not enter the app-stream list"
    assert_contains "$qml" 'if (name === root.selfAppName || name === "libcanberra")' \
        "the shell's own sounds and Plasma feedback should both be filtered"
}

run_tests
