#!/usr/bin/env bash
# suite: fast
#
# `caelestia-update --rollback` is what the shell's crash ladder calls when safe mode did
# not help. What is checked here is that it puts the recorded build back, records the run
# the Updates page reads, and leaves the restart to whoever asked for it.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATER="$REPO_ROOT/src/bin/caelestia-update"

# A checkout with two builds, a home whose shell is on the newer one and a rollback point
# naming the older one. Prints the root; the two revisions are left in old/new files.
make_rollback_fixture() {
    local root repo old new
    root="$(new_tmpdir)"
    repo="$root/home/.config/caelestia-update/repo"
    mkdir -p "$repo/scripts" "$repo/.github" \
        "$root/home/.config/quickshell/caelestia" \
        "$root/home/.local/lib/caelestia" \
        "$root/home/.local/state/caelestia" \
        "$root/home/.runtime" \
        "$root/home/.local/bin"
    cp "$REPO_ROOT/scripts/lib/update-state.sh" "$root/home/.local/lib/caelestia/update-state.sh"

    git -C "$repo" init -q
    git -C "$repo" config user.email test@example.invalid
    git -C "$repo" config user.name Test
    printf 'VERSION=2.7.0\n' > "$repo/.github/version.env"
    local step
    for step in 03-deploy-configs 08-build-shell; do
        {
            printf '#!/bin/bash\n'
            printf 'printf "%%s\\n" %s >> "%s/steps.log"\n' "$step" "$root"
        } > "$repo/scripts/$step.sh"
        chmod +x "$repo/scripts/$step.sh"
    done
    git -C "$repo" add -A
    git -C "$repo" commit -q -m old
    old="$(git -C "$repo" rev-parse HEAD)"

    printf 'VERSION=2.8.0\n' > "$repo/.github/version.env"
    git -C "$repo" commit -qam new
    new="$(git -C "$repo" rev-parse HEAD)"

    printf '%s\n' "$new" > "$root/home/.config/quickshell/caelestia/.current_commit"
    printf 'main\n' > "$root/home/.config/quickshell/caelestia/.update_branch"
    printf '%s|2.7.0|1700000000\n' "$old" > "$root/home/.local/state/caelestia/rollback-point"
    printf '%s\n' "$old" > "$root/old"
    printf '%s\n' "$new" > "$root/new"
    printf '%s\n' "$root"
}

run_rollback() {
    local root="$1" status
    status="$(cd "$root" && env HOME="$root/home" \
        XDG_STATE_HOME="$root/home/.local/state" \
        XDG_RUNTIME_DIR="$root/home/.runtime" \
        CAELESTIA_ROLLBACK_NO_RESTART=1 \
        bash "$UPDATER" --rollback > "$root/out.log" 2>&1; echo $?)"
    printf '%s\n' "$status"
}

test_rollback_restores_the_recorded_build() {
    command -v git >/dev/null 2>&1 || { skip_test "git is not installed"; return 0; }
    local root status
    root="$(make_rollback_fixture)"

    status="$(run_rollback "$root")"
    assert_eq "0" "$status" "the rollback should succeed"

    assert_eq "$(cat "$root/old")" "$(git -C "$root/home/.config/caelestia-update/repo" rev-parse HEAD)" \
        "the checkout is back on the build the update replaced"
    assert_eq "$(cat "$root/old")" "$(cat "$root/home/.config/quickshell/caelestia/.current_commit")" \
        "and the installed build is recorded as that one"
    assert_eq $'03-deploy-configs\n08-build-shell' "$(cat "$root/steps.log")" \
        "the deploy and build steps ran again for it"
}

test_rollback_leaves_a_record_the_updates_page_reads() {
    command -v git >/dev/null 2>&1 || { skip_test "git is not installed"; return 0; }
    local root
    root="$(make_rollback_fixture)"
    run_rollback "$root" >/dev/null

    assert_eq "rolled-back|2.7.0|0|0" "$(cut -d"|" -f1-4 "$root/home/.local/state/caelestia/last-update")" \
        "the run says it rolled back, and names the build it restored"
    assert_contains "$(cat "$root/home/.local/state/caelestia/update-log")" '|rolled-back|' \
        "and the run log has the line for it"
}

test_rollback_with_nothing_to_go_back_to_fails_and_says_so() {
    command -v git >/dev/null 2>&1 || { skip_test "git is not installed"; return 0; }
    local root status
    root="$(make_rollback_fixture)"
    rm -f "$root/home/.local/state/caelestia/rollback-point"

    status="$(run_rollback "$root")"
    assert_eq "1" "$status" "without a rollback point the run fails"
    assert_eq "failed|main|1|0" "$(cut -d"|" -f1-4 "$root/home/.local/state/caelestia/last-update")" \
        "and records the failure rather than claiming success"
    assert_file_missing "$root/steps.log" "nothing is rebuilt"
}

test_a_rollback_to_the_running_build_changes_nothing() {
    command -v git >/dev/null 2>&1 || { skip_test "git is not installed"; return 0; }
    local root status
    root="$(make_rollback_fixture)"
    printf '%s|2.8.0|1700000000\n' "$(cat "$root/new")" > "$root/home/.local/state/caelestia/rollback-point"
    printf 'ok|2.8.0|0|0\n' > "$root/home/.local/state/caelestia/last-update"

    status="$(run_rollback "$root")"
    assert_eq "0" "$status" "the recorded build already being installed is not an error"
    assert_file_missing "$root/steps.log" "nothing is rebuilt for it"
    assert_eq "ok|2.8.0|0|0" "$(cut -d"|" -f1-4 "$root/home/.local/state/caelestia/last-update")" \
        "and the outcome on the page is left as it was"
}

run_tests
