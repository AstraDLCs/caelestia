#!/usr/bin/env bash
# Single contract for the shell update state files.

record_installed_revision() {
    local bundle="$1" config="$2" channel="${3:-}"

    if [[ "${CAELESTIA_SKIP_BUILD:-0}" == "1" ]]; then
        return 1
    fi

    if ! git -C "$bundle" rev-parse --git-dir >/dev/null 2>&1; then
        return 1
    fi

    mkdir -p -- "$config" || return 1

    # A checkout parked on a feature branch must not silently re-point the
    # update channel (issue #565): only a real channel is a fact worth
    # recording, anything else leaves the previously tracked branch alone.
    local branch
    branch="$(git -C "$bundle" rev-parse --abbrev-ref HEAD 2>/dev/null)" || branch=""
    if [[ -n "$channel" ]]; then
        branch="$channel"
    fi
    case "$branch" in
        main | dev)
            update_state_set_branch "$config" "$branch" || return 1
            ;;
    esac

    git -C "$bundle" rev-parse HEAD > "$config/.current_commit" 2>/dev/null || {
        rm -f -- "$config/.current_commit"
        return 1
    }

    printf '%s\n' "$bundle" > "$config/.checkout" 2>/dev/null || true

    if [[ -f "$bundle/.github/version.env" ]]; then
        cp -- "$bundle/.github/version.env" "$config/.current_version" 2>/dev/null || true
    else
        git -C "$bundle" show HEAD:.github/version.env > "$config/.current_version" 2>/dev/null || true
    fi

    return 0
}

# Only main and dev are channels; the callers above and below depend on
# that, so reject anything else rather than writing a branch no reader
# will honor.
update_state_set_branch() {
    local config="$1" branch="$2"

    case "$branch" in
        main | dev) ;;
        *) return 1 ;;
    esac

    mkdir -p -- "$config" || return 1
    printf '%s\n' "$branch" > "$config/.update_branch" || return 1
    return 0
}

update_state_read_branch() {
    local config="$1" branch=""
    branch="$(cat "$config/.update_branch" 2>/dev/null)" || branch=""
    case "$branch" in
        main | dev)
            printf '%s\n' "$branch"
            ;;
        *)
            printf 'main\n'
            ;;
    esac
}

update_state_read_commit() {
    local config="$1"
    cat "$config/.current_commit" 2>/dev/null || true
}

update_state_dir() {
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
}

update_state_read_line() { # <dir> <file>
    local line=""
    line="$(cat "$1/$2" 2>/dev/null)" || line=""
    printf '%s\n' "$line"
}

update_state_write_line() { # <dir> <file> <line>
    local dir="$1" file="$2" line="$3"
    mkdir -p -- "$dir" 2>/dev/null || return 1
    printf '%s\n' "$line" > "$dir/$file" 2>/dev/null || return 1
}

update_state_remove() { # <dir> <file>
    rm -f -- "$1/$2" 2>/dev/null || true
}

update_state_set_deferral() { # <dir> <target> <until> [reason]
    update_state_write_line "$1" deferral "${2}|${3}|${4:-}"
}

update_state_read_deferral() {
    update_state_read_line "$1" deferral
}

update_state_mark_seen() { # <dir> <target> <epoch>
    local dir="$1" seen
    seen="$(update_state_read_line "$dir" seen)"
    [ -n "$seen" ] && return 0
    update_state_write_line "$dir" seen "${2}|${3}"
}

update_state_read_seen() {
    update_state_read_line "$1" seen
}

update_state_mark_highest() { # <dir> <target> <released> <now>
    local dir="$1" line previous
    line="$(update_state_read_line "$dir" highest)"
    previous="$(printf '%s' "$line" | cut -d'|' -f2)"
    if [ -n "$previous" ] && [ "${3:-0}" -le "${previous:-0}" ]; then
        return 0
    fi
    update_state_write_line "$dir" highest "${2}|${3}|${4}"
}

update_state_read_highest() {
    update_state_read_line "$1" highest
}

update_state_set_rollback_point() { # <dir> <commit> <version> <now>
    update_state_write_line "$1" rollback-point "${2}|${3}|${4}"
}

update_state_read_rollback_point() {
    update_state_read_line "$1" rollback-point
}

update_state_clear_rollback_point() {
    update_state_remove "$1" rollback-point
}

update_state_write_verify() { # <dir> <status> <check> <now>
    update_state_write_line "$1" verify "${2}|${3}|${4}"
}

update_state_read_verify() {
    update_state_read_line "$1" verify
}

update_state_append_log() { # <dir> <line>
    mkdir -p -- "$1" 2>/dev/null || return 1
    printf '%s\n' "$2" >> "$1/update-log" 2>/dev/null || return 1
}

update_state_read_log() { # <dir> [count]
    local file="$1/update-log"
    [ -f "$file" ] || return 0
    tail -n "${2:-10}" "$file" 2>/dev/null || true
}

# The time is the fifth field: the shell only announces an outcome that is still news, so a
# login an hour later does not replay the notification.
update_state_write_record() { # <dir> <file> <status> <label> [code] [logout]
    update_state_write_line "$1" "$2" "${3}|${4}|${5:-0}|${6:-0}|$(date +%s)"
}

update_state_write_progress() { # <dir> <index> <total> <text>
    update_state_write_line "$1" progress "${2}|${3}|${4}|$(date +%s)"
}

# A development run moves between commits, so a record naming only the channel says nothing
# about what changed. The main channel keeps talking in versions.
update_state_build_label() { # <channel> <revision> <fallback>
    if [ "$1" = "main" ] || [ -z "${2:-}" ]; then
        printf '%s\n' "${3:-}"
        return 0
    fi
    printf '%s\n' "${2:0:7}"
}

update_state_log_run() { # <dir> <from> <to> <channel> <result> <seconds>
    update_state_append_log "$1" "$(date -Iseconds 2>/dev/null || date)|${2:-unknown}|${3:-}|${4:-}|${5}|${6:-0}"
}
