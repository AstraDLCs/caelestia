#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$REPO_ROOT/src/bin/caelestia-verify-install"

make_home() { # <dir> <commit> <provenance-revision>
    local home="$1" commit="$2" revision="$3"
    mkdir -p "$home/.config/quickshell/caelestia" \
        "$home/.local/lib/qt6/qml/Caelestia/Config" \
        "$home/.local/lib/caelestia" \
        "$home/state"
    printf '%s\n' "$commit" > "$home/.config/quickshell/caelestia/.current_commit"
    printf 'VERSION=v2.9.0\n' > "$home/.config/quickshell/caelestia/.current_version"
    : > "$home/.local/lib/qt6/qml/Caelestia/Config/qmldir"
    : > "$home/.local/lib/qt6/qml/Caelestia/Config/libCaelestiaConfigplugin.so"
    printf '{"source_revision": "%s"}\n' "$revision" > "$home/.local/lib/caelestia/build-provenance.json"
}

run_verify() { # <home>
    HOME="$1" XDG_STATE_HOME="$1/state" CAELESTIA_DATA_DIR="$1/.local/lib/caelestia" \
        bash "$HELPER" --no-liveness
}

test_a_matching_install_verifies() {
    local tmp status record
    tmp="$(new_tmpdir)"
    make_home "$tmp/home" "abc1234def567890" "abc1234def567890"

    run_verify "$tmp/home" >/dev/null 2>&1
    status=$?

    assert_status 0 "$status" "a matching install should verify"
    record="$(cat "$tmp/home/state/caelestia/verify" 2>/dev/null)"
    assert_contains "$record" "ok|all" "the record says the install checked out"
}

test_a_foreign_provenance_fails() {
    local tmp status record
    tmp="$(new_tmpdir)"
    make_home "$tmp/home" "abc1234def567890" "9999999"

    run_verify "$tmp/home" >/dev/null 2>&1
    status=$?

    assert_status 1 "$status" "an install built from another revision must not verify"
    record="$(cat "$tmp/home/state/caelestia/verify" 2>/dev/null)"
    assert_contains "$record" "failed|provenance" "the record names the check that failed"
}

test_a_missing_plugin_fails() {
    local tmp status record
    tmp="$(new_tmpdir)"
    make_home "$tmp/home" "abc1234def567890" "abc1234def567890"
    rm -f "$tmp/home/.local/lib/qt6/qml/Caelestia/Config/libCaelestiaConfigplugin.so"

    run_verify "$tmp/home" >/dev/null 2>&1
    status=$?

    assert_status 1 "$status" "a missing plugin library must not verify"
    record="$(cat "$tmp/home/state/caelestia/verify" 2>/dev/null)"
    assert_contains "$record" "failed|plugin" "the record names the plugin check"
}

test_an_install_without_a_revision_is_skipped() {
    local tmp status record
    tmp="$(new_tmpdir)"
    make_home "$tmp/home" "abc1234def567890" "abc1234def567890"
    rm -f "$tmp/home/.config/quickshell/caelestia/.current_commit"

    run_verify "$tmp/home" >/dev/null 2>&1
    status=$?

    assert_status 0 "$status" "a package install has no revision to check, which is not a failure"
    record="$(cat "$tmp/home/state/caelestia/verify" 2>/dev/null)"
    assert_contains "$record" "skipped|no-commit" "the record says why nothing was checked"
}

run_tests
