#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

DEFAULT_REV="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
OTHER_REV="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

# a prompt has nobody to answer it, so the run makes the non-interactive choice instead of
# waiting for an answer nothing will type.
without_tty() {
    python3 -c 'import os, sys
os.setsid()
os.execvp(sys.argv[1], sys.argv[1:])' "$@"
}

make_update_bundle() {
    local root="$1" log="$2" failing="${3:-}" recorded="${4:-$DEFAULT_REV}"
    mkdir -p "$root/scripts/lib" "$root/shell/scripts"
    cp "$REPO_ROOT/update.sh" "$root/update.sh"
    cp "$REPO_ROOT/scripts/lib/log.sh" "$REPO_ROOT/scripts/lib/privileges.sh" \
        "$REPO_ROOT/scripts/lib/install-fs.sh" "$REPO_ROOT/scripts/lib/runtime-dir.sh" \
        "$REPO_ROOT/scripts/lib/submodules.sh" "$REPO_ROOT/scripts/lib/update-state.sh" \
        "$root/scripts/lib/"

    for step in 03-deploy-configs.sh 08-build-shell.sh 09-system-tweaks.sh; do
        {
            printf '#!/bin/bash\n'
            printf 'printf '\''%%s\\n'\'' '\''%s'\'' >> '\''%s'\''\n' "${step%.sh}" "$log"
            if [[ "$step" == "08-build-shell.sh" ]]; then
                printf 'mkdir -p "$HOME/.config/quickshell/caelestia"\n'
                printf 'printf '\''%%s\\n'\'' '\''%s'\'' > "$HOME/.config/quickshell/caelestia/.current_commit"\n' \
                    "$recorded"
            fi
            if [[ "$step" == "$failing" ]]; then
                printf 'exit 7\n'
            fi
        } > "$root/scripts/$step"
        chmod +x "$root/scripts/$step"
    done

    cat > "$root/shell/scripts/restart_shell.sh" <<EOF
#!/bin/bash
mkdir -p "\${XDG_STATE_HOME}/caelestia"
printf 'ready\\n' > "\${XDG_STATE_HOME}/caelestia/scheme.json"
EOF
    chmod +x "$root/shell/scripts/restart_shell.sh"
}

make_update_home() {
    local root="$1" recorded="${2:-$DEFAULT_REV}" home
    home="$root/home"
    mkdir -p "$home/.runtime" "$home/.config/quickshell/caelestia" "$home/.local/state/caelestia"
    printf '%s\n' "$recorded" > "$home/.config/quickshell/caelestia/.current_commit"

    printf '%s\n' "$home"
}

# Runs the bundle the way the shell does: no terminal, and the tools it probes stubbed.
run_update() {
    local root="$1" home="$2" log_name="${3:-update.log}" git_body="${4:-exit 0}" command

    mkdir -p "$root/bin"
    for command in git cmake make caelestia; do
        stub_bin "$root/bin" "$command" "$git_body"
    done

    without_tty env HOME="$home" XDG_CONFIG_HOME="$home/.config" \
        XDG_STATE_HOME="$home/.local/state" \
        XDG_RUNTIME_DIR="$home/.runtime" \
        PATH="$root/bin:$PATH" bash "$root/update.sh" > "$root/$log_name" 2>&1
    printf '%s\n' "$?"
}

# The outcome without its trailing time, which is what the assertions below pin; the
# stamp itself is checked once, where the shell's announcement depends on it.
record_of() {
    cut -d'|' -f1-4 "$1/.local/state/caelestia/last-update" 2>/dev/null
}

record_time_of() {
    cut -d'|' -f5 "$1/.local/state/caelestia/last-update" 2>/dev/null
}

test_update_runs_twice_in_an_isolated_home() {
    local root home log calls status expected
    root="$(new_tmpdir)"
    make_update_bundle "$root" "$root/steps.log"
    home="$(make_update_home "$root")"
    log="$root/steps.log"

    status="$(run_update "$root" "$home" first.log)"
    assert_status 0 "$status" "the first isolated update should succeed"

    status="$(run_update "$root" "$home" second.log)"
    assert_status 0 "$status" "the repeated isolated update should succeed"

    calls="$(cat "$log")"
    expected=$'03-deploy-configs\n08-build-shell\n09-system-tweaks\n03-deploy-configs\n08-build-shell\n09-system-tweaks'
    assert_eq "$expected" "$calls" "update should run its core steps in order on both runs"
    assert_file_exists "$home/.local/state/caelestia/scheme.json"
}

test_a_finished_update_is_recorded_where_the_shell_reads_it() {
    local root home status record stamp now
    root="$(new_tmpdir)"
    make_update_bundle "$root" "$root/steps.log"
    home="$(make_update_home "$root")"

    status="$(run_update "$root" "$home")"
    assert_status 0 "$status" "the isolated update should succeed"

    record="$(record_of "$home")"
    assert_eq "ok|main|0|0" "$record" \
        "a run that restarted the shell should leave the record caelestia-update writes"

    # The shell announces an outcome only while it is news, so the time has to be there
    # and has to be the time of the run.
    stamp="$(record_time_of "$home")"
    now="$(date +%s)"
    if ! [[ "$stamp" =~ ^[0-9]+$ ]] || ((stamp < now - 60 || stamp > now + 60)); then
        fail "the record should carry the time of the run, got '$stamp'"
    fi
}

test_a_failed_step_is_recorded_too() {
    local root home status record
    root="$(new_tmpdir)"
    make_update_bundle "$root" "$root/steps.log" 08-build-shell.sh
    home="$(make_update_home "$root")"

    status="$(run_update "$root" "$home")"
    assert_status 1 "$status" "a failed build should fail the update"

    record="$(record_of "$home")"
    assert_eq "failed|main|1|0" "$record" \
        "a failed run should say so, not leave the page showing the update it never applied"
}

test_a_rebuilt_shell_is_left_for_the_next_login() {
    local root home status record
    root="$(new_tmpdir)"
    make_update_bundle "$root" "$root/steps.log" "" "$OTHER_REV"
    home="$(make_update_home "$root" "$DEFAULT_REV")"

    status="$(run_update "$root" "$home" "" "exit 1")"
    assert_status 0 "$status" "an update that rebuilt the shell should still succeed"

    assert_file_missing "$home/.local/state/caelestia/scheme.json"
    record="$(record_of "$home")"
    assert_eq "ok|main|0|1" "$record" \
        "the record should ask for a logout rather than claim a restarted shell"
}

test_each_update_step_failure_stops_before_the_next_step() {
    local root home log failing next status calls
    for failing in 03-deploy-configs.sh 08-build-shell.sh 09-system-tweaks.sh; do
        root="$(new_tmpdir)"
        make_update_bundle "$root" "$root/steps.log" "$failing"
        home="$(make_update_home "$root")"
        log="$root/steps.log"

        status="$(run_update "$root" "$home")"
        if [[ "$failing" == "09-system-tweaks.sh" ]]; then
            assert_status 0 "$status" "$failing is intentionally non-fatal"
        else
            assert_status 1 "$status" "$failing should make the isolated update fail"
        fi
        calls="$(cat "$log")"
        assert_contains "$calls" "${failing%.sh}" "$failing should be reached before failure"

        case "$failing" in
            03-deploy-configs.sh) next="08-build-shell" ;;
            08-build-shell.sh) next="09-system-tweaks" ;;
            *) next="" ;;
        esac
        if [[ -n "$next" ]]; then
            assert_not_contains "$calls" "$next" "a failure in $failing must stop before $next"
        fi
    done
}

run_tests
