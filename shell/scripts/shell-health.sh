#!/usr/bin/env bash
# What the shell's last start did, and what to do about it.
#
# The shell runs under systemd, which restarts it when it dies. That restart is automatic,
# but repeating the same broken start is not a recovery: one bad config, plugin or update
# makes every attempt fail the same way. This file keeps the score in the state directory,
# beside the update state, and is the one place that decides what the next attempt does.
#
#   shell-start     <epoch>|<build>                        written before the exec
#   shell-healthy   <epoch>|<build>                        written by the shell once it is up
#   shell-crash     <epoch>|<result>|<status>|<detail>     the last run that died
#   shell-streak    <count>|<firstEpoch>                   failed starts that never became healthy
#   safe-mode       flag file                              plugins are not loaded
#   shell-recovery  <kind>|<detail>|<epoch>|<ack>          what the launcher had to change
#   rollback-attempted  flag file                          the one rollback for this streak is used
#
# A crash after the healthy mark is a working shell that died: restarting it is enough and
# the streak is left alone. Only starts that never became healthy count toward safe mode.
set -uo pipefail

# Starts in a row that never became healthy before plugins are left out, and again before
# the build the update replaced is put back.
SAFE_MODE_AFTER=3
ROLLBACK_AFTER=6
# A start that dies within this many seconds of its healthy mark is the same broken start,
# not a working shell that crashed later.
HEALTHY_RUN_SECONDS=60

shell_health_dir() {
    if [ -n "${CAELESTIA_HEALTH_DIR:-}" ]; then
        printf '%s\n' "$CAELESTIA_HEALTH_DIR"
        return 0
    fi
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
}

# Where the shell's config lives. The wrappers export CAELESTIA_SHELL_CONFIG; a unit hook
# (ExecStopPost, OnFailure) does not run the wrapper, so it falls back to the same two
# layouts the CLI resolves.
shell_health_config_dir() {
    local candidate
    if [ -n "${CAELESTIA_SHELL_CONFIG:-}" ]; then
        dirname -- "$CAELESTIA_SHELL_CONFIG"
        return 0
    fi
    for candidate in /etc/xdg/quickshell/caelestia/shell.qml "$HOME/.config/quickshell/caelestia/shell.qml"; do
        if [ -f "$candidate" ]; then
            dirname -- "$candidate"
            return 0
        fi
    done
    printf '%s\n' "$HOME/.config/quickshell/caelestia"
}

shell_health_unit() {
    printf '%s\n' "${CAELESTIA_HEALTH_UNIT:-caelestia-shell.service}"
}

# Where the updater records what it installed. It always writes there, in the user's own
# config directory, even for a packaged install whose shell config itself lives in /etc.
shell_health_install_dir() {
    local candidate state="${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia"
    for candidate in "$state" "$(shell_health_config_dir)"; do
        if [ -e "$candidate/.current_commit" ] || [ -e "$candidate/.current_version" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    printf '%s\n' "$state"
}

shell_health_installed_commit() {
    local file
    file="$(shell_health_install_dir)/.current_commit"
    [ -r "$file" ] || return 0
    tr -d '[:space:]' < "$file" 2>/dev/null || true
}

shell_health_read() { # <file>
    cat "$(shell_health_dir)/$1" 2>/dev/null || true
}

shell_health_mkdir() {
    mkdir -p -- "$(shell_health_dir)" 2>/dev/null
}

shell_health_write() { # <file> <line>
    shell_health_mkdir || return 1
    printf '%s\n' "$2" > "$(shell_health_dir)/$1" 2>/dev/null || return 1
}

# A flag file: the file being there is the fact, its contents say nothing.
shell_health_touch() { # <file>
    shell_health_mkdir || return 1
    : > "$(shell_health_dir)/$1" 2>/dev/null || return 1
}

shell_health_build() {
    local commit
    commit="$(shell_health_installed_commit)"
    if [ -n "$commit" ]; then
        printf '%s\n' "${commit:0:7}"
    else
        printf 'unknown\n'
    fi
}

shell_health_streak_count() {
    local line count
    line="$(shell_health_read shell-streak)"
    count="${line%%|*}"
    case "$count" in
        '' | *[!0-9]*) count=0 ;;
    esac
    printf '%s\n' "$count"
}

shell_health_streak_first() {
    local line first
    line="$(shell_health_read shell-streak)"
    first="${line#*|}"
    case "$first" in
        '' | *[!0-9]*) first="" ;;
    esac
    printf '%s\n' "$first"
}

# The last error the shell printed on the run that started at <since>. Quickshell reports a
# config it cannot load as an ERROR line followed by the `caused by` chain; the last line of
# that chain is the one that names the file and the reason, so that is what is kept.
shell_health_last_error() { # <since-epoch>
    local since="$1" line=""
    command -v journalctl >/dev/null 2>&1 || return 0
    line="$(journalctl --user -u "$(shell_health_unit)" --since "@$since" --no-pager -o cat 2>/dev/null |
        grep -E 'ERROR:|Failed to load configuration' | tail -n 1 || true)"
    line="$(printf '%s' "$line" | sed -E $'s/\x1b\\[[0-9;]*[A-Za-z]//g')"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    printf '%s' "${line:0:300}"
}

shell_health_record_failure() { # <result> <status>
    local result="${1:-exit-code}" status="${2:-0}" now start_line start_epoch healthy_line healthy_epoch dir
    local count first detail healthy_run=0

    now="$(date +%s)"
    start_line="$(shell_health_read shell-start)"
    start_epoch="${start_line%%|*}"
    case "$start_epoch" in
        '' | *[!0-9]*) start_epoch="$now" ;;
    esac
    healthy_line="$(shell_health_read shell-healthy)"
    healthy_epoch="${healthy_line%%|*}"
    case "$healthy_epoch" in
        '' | *[!0-9]*) healthy_epoch="" ;;
    esac

    if [ -n "$healthy_epoch" ] && [ "$healthy_epoch" -ge "$start_epoch" ] && [ $((now - start_epoch)) -ge "$HEALTHY_RUN_SECONDS" ]; then
        healthy_run=1
    fi

    # A clean stop, or a run that stayed healthy long enough to prove safe mode was not
    # hiding a broken start: it has done its job, so the next start can load plugins again.
    # The recovery record stays so the notice still explains what happened.
    dir="$(shell_health_dir)"
    if [ -e "$dir/safe-mode" ] && { [ "$result" = "success" ] || [ "$healthy_run" = 1 ]; }; then
        rm -f "$dir/safe-mode" 2>/dev/null || true
    fi

    # A clean stop (logout, `systemctl restart`) is not a failure.
    if [ "$result" = "success" ]; then
        return 0
    fi

    detail="$(shell_health_last_error "$start_epoch")"
    shell_health_write shell-crash "$now|$result|$status|$detail" || true

    # The shell became healthy and then ran for a while: it was working, and restarting it
    # is the whole fix. Nothing about its plugins or its update is suspect yet. A crash in
    # the first minute is not that: it is the same broken start, and the healthy mark five
    # seconds in is what the broken start still gets.
    if [ "$healthy_run" = 1 ]; then
        return 0
    fi

    count="$(shell_health_streak_count)"
    first="$(shell_health_streak_first)"
    [ -n "$first" ] || first="$now"
    count=$((count + 1))
    shell_health_write shell-streak "$count|$first" || true
}

shell_health_rollback() {
    local state point previous current updater
    state="$(shell_health_dir)"
    point="$(cat "$state/rollback-point" 2>/dev/null || true)"
    previous="${point%%|*}"
    [ -n "$previous" ] || return 1
    current="$(shell_health_installed_commit)"
    [ -n "$current" ] || return 1
    [ "$previous" != "$current" ] || return 1
    updater="$(command -v caelestia-update 2>/dev/null || true)"
    [ -n "$updater" ] || return 1

    # Whoever called this is the shell's own start and decides what runs next, so the
    # updater must not restart the unit underneath it.
    if ! CAELESTIA_ROLLBACK_NO_RESTART=1 "$updater" --rollback >/dev/null 2>&1; then
        return 1
    fi
    shell_health_write shell-recovery "rolled-back|${previous:0:7}|$(date +%s)|0" || true
    return 0
}

# Decides and records what the next start is: prints `safe` for safe mode, `normal`
# otherwise, and writes shell-start so the run has a record before any QML exists.
shell_health_prepare() {
    local dir count
    dir="$(shell_health_dir)"
    count="$(shell_health_streak_count)"

    # This many starts in a row have now failed without ever becoming a working shell. The
    # same configuration has been tried over and over, so the next one leaves plugins out.
    if [ "$count" -ge "$SAFE_MODE_AFTER" ] && [ ! -e "$dir/safe-mode" ]; then
        shell_health_touch safe-mode || true
        shell_health_write shell-recovery "safe-mode||$(date +%s)|0" || true
    fi

    # Safe mode did not help either and the updater left a build to go back to: restore
    # it, once for this streak, then try again normally.
    if [ -e "$dir/safe-mode" ] && [ "$count" -ge "$ROLLBACK_AFTER" ] && [ ! -e "$dir/rollback-attempted" ]; then
        shell_health_touch rollback-attempted || true
        if shell_health_rollback; then
            rm -f "$dir/safe-mode" 2>/dev/null || true
        fi
    fi

    shell_health_write shell-start "$(date +%s)|$(shell_health_build)" || true
    if [ -e "$dir/safe-mode" ]; then
        printf 'safe\n'
    else
        printf 'normal\n'
    fi
}

shell_health_healthy() {
    local dir
    dir="$(shell_health_dir)"
    shell_health_write shell-healthy "$(date +%s)|$(shell_health_build)" || true
    rm -f "$dir/shell-streak" "$dir/rollback-attempted" "$dir/rollback-point" 2>/dev/null || true
}

# Folders the Quickshell crash handler wrote, newest first, as <epoch>|<path>. The handler
# relaunches the shell in place, so no wrapper runs and these folders are the only trace a
# signal crash leaves.
shell_health_crashes() { # [count]
    local dir="${CAELESTIA_CRASHES_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/crashes}"
    [ -d "$dir" ] || return 0
    find "$dir" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' 2>/dev/null |
        sort -rn | head -n "${1:-20}" |
        while IFS=' ' read -r time path; do
            printf '%s|%s\n' "${time%%.*}" "$path"
        done
}

# A crash loop the handler relaunched through. The flag goes on directly; the notice is
# recorded on the transition only, so a shell that is already in safe mode does not show a
# fresh notice on every start.
shell_health_native_loop() {
    local dir
    dir="$(shell_health_dir)"
    [ -e "$dir/safe-mode" ] && return 0
    shell_health_touch safe-mode || true
    shell_health_write shell-recovery "native-crash||$(date +%s)|0" || true
}

shell_health_ack() {
    local line kind detail epoch
    line="$(shell_health_read shell-recovery)"
    [ -n "$line" ] || return 0
    IFS='|' read -r kind detail epoch _ <<< "$line"
    shell_health_write shell-recovery "${kind}|${detail}|${epoch:-0}|1" || true
}

shell_health_safe_mode() { # <on|off>
    local dir
    dir="$(shell_health_dir)"
    case "${1:-}" in
        on) shell_health_touch safe-mode || return 2 ;;
        off) rm -f "$dir/safe-mode" "$dir/shell-streak" "$dir/rollback-attempted" 2>/dev/null || true ;;
        *)
            printf 'Usage: caelestia safe-mode <on|off>\n' >&2
            return 2
            ;;
    esac
    return 0
}

# The unit gave up: every escalation was already tried. Say so once, in the journal and
# as a notification when anything is left to draw one (the shell is the notification
# server, so that usually means kdialog or nothing at all).
shell_health_failed() {
    local count detail marker message
    count="$(shell_health_streak_count)"
    detail="$(shell_health_read shell-crash)"
    message="Caelestia did not start after ${count} attempts. Run 'caelestia shell -l' to see why."

    printf '%s\n' "$message" >&2
    if [ -n "$detail" ]; then
        printf 'Last failure: %s\n' "$detail" >&2
    fi

    marker="${XDG_RUNTIME_DIR:-}/caelestia-shell-failed-notified"
    if [ -z "${XDG_RUNTIME_DIR:-}" ] || [ -e "$marker" ]; then
        return 0
    fi
    command -v timeout >/dev/null 2>&1 || return 0
    if command -v notify-send >/dev/null 2>&1 &&
        timeout 2s notify-send -a Caelestia -u critical -i dialog-error 'Caelestia did not start' "$message" 2>/dev/null; then
        : > "$marker" 2>/dev/null || true
    elif command -v kdialog >/dev/null 2>&1 &&
        timeout 4s kdialog --title 'Caelestia did not start' --passivepopup "$message" 8 2>/dev/null; then
        : > "$marker" 2>/dev/null || true
    fi
    return 0
}

shell_health_when() { # <epoch>
    local epoch="$1"
    [ -n "$epoch" ] || return 0
    case "$epoch" in
        '' | *[!0-9]*) return 0 ;;
    esac
    date -d "@$epoch" '+%d %b %Y, %H:%M' 2>/dev/null || printf '%s' "$epoch"
}

shell_health_crash_text() { # <result> <status>
    case "$1" in
        signal)
            case "$2" in
                4) printf 'illegal instruction (SIGILL)' ;;
                6) printf 'aborted (SIGABRT)' ;;
                7) printf 'bus error (SIGBUS)' ;;
                8) printf 'floating point error (SIGFPE)' ;;
                11) printf 'segmentation fault (SIGSEGV)' ;;
                *) printf 'killed by signal %s' "$2" ;;
            esac
            ;;
        timeout) printf 'timed out' ;;
        exit-code) printf 'exited with status %s' "${2:-1}" ;;
        *) printf '%s %s' "$1" "${2:-}" ;;
    esac
}

# What the shell knows about its own last starts, in the words the health page uses.
shell_health_status() {
    local dir line kind detail epoch ack count first result status
    dir="$(shell_health_dir)"
    printf 'Caelestia shell health (%s)\n' "$dir"

    printf '  build:       %s\n' "$(shell_health_build)"

    line="$(shell_health_read shell-healthy)"
    epoch="${line%%|*}"
    if [ -n "$epoch" ]; then
        printf '  healthy:     %s\n' "$(shell_health_when "$epoch")"
    else
        printf '  healthy:     never\n'
    fi

    count="$(shell_health_streak_count)"
    first="$(shell_health_streak_first)"
    if [ "$count" -gt 0 ]; then
        printf '  attempts:    %s failed start(s) in a row (since %s)\n' "$count" "$(shell_health_when "$first")"
    else
        printf '  attempts:    none failed\n'
    fi

    if [ -e "$dir/safe-mode" ]; then
        printf '  plugins:     turned off (safe mode)\n'
    else
        printf '  plugins:     loaded\n'
    fi

    line="$(shell_health_read shell-crash)"
    if [ -n "$line" ]; then
        IFS='|' read -r epoch result status detail <<< "$line"
        printf '  last crash:  %s, %s\n' "$(shell_health_crash_text "$result" "$status")" "$(shell_health_when "$epoch")"
        if [ -n "${detail:-}" ]; then
            printf '               %s\n' "$detail"
        fi
    else
        printf '  last crash:  none\n'
    fi

    line="$(shell_health_read shell-recovery)"
    if [ -n "$line" ]; then
        IFS='|' read -r kind detail epoch ack <<< "$line"
        printf '  recovery:    %s%s at %s%s\n' "$kind" "${detail:+ ($detail)}" "$(shell_health_when "$epoch")" "$([ "${ack:-0}" = 1 ] && printf ' (seen)' || printf ' (not seen yet)')"
    fi
}

# Clears what the shell has to say about its trouble. The healthy mark and the rollback
# already spent are state the ladder reasons with, not records to hide: without the mark a
# later crash would read as a start that never got up, and without the rollback flag the
# same build would be restored again and again.
shell_health_clear() {
    local dir
    dir="$(shell_health_dir)"
    rm -f "$dir/shell-start" "$dir/shell-crash" "$dir/shell-streak" "$dir/shell-recovery" 2>/dev/null || true
}

main() {
    case "${1:-}" in
        prepare) shell_health_prepare ;;
        stop) shell_health_record_failure "${SERVICE_RESULT:-exit-code}" "${EXIT_STATUS:-0}" ;;
        healthy) shell_health_healthy ;;
        ack) shell_health_ack ;;
        native-loop) shell_health_native_loop ;;
        crashes) shell_health_crashes ;;
        failed) shell_health_failed ;;
        safe-mode) shell_health_safe_mode "${2:-}" ;;
        status) shell_health_status ;;
        clear) shell_health_clear ;;
        *)
            printf 'Usage: shell-health.sh <prepare|stop|healthy|ack|native-loop|crashes|failed|safe-mode on|off|status|clear>\n' >&2
            return 2
            ;;
    esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    main "$@"
fi
