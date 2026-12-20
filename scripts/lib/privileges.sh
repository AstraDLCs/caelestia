#!/usr/bin/env bash
if [[ -z "${CAELESTIA_PRIVILEGES_SOURCED:-}" ]]; then
CAELESTIA_PRIVILEGES_SOURCED=1
if [[ -z "${CAELESTIA_SUDO_ENTRY_TOKEN:-}" ]]; then
    CAELESTIA_SUDO_ENTRY_TOKEN="${CAELESTIA_SUDO_TOKEN:-}"
fi
unset CAELESTIA_SUDO_TOKEN
export -n CAELESTIA_SUDO_ENTRY_TOKEN 2>/dev/null || true

caelestia_system_stat() {
    if [[ -x /usr/bin/stat ]]; then
        /usr/bin/stat "$@"
    elif [[ -x /bin/stat ]]; then
        /bin/stat "$@"
    else
        return 1
    fi
}

caelestia_trusted_executable() {
    local path="$1" owner mode

    [[ "$path" == /* && -f "$path" && -x "$path" ]] || return 1
    owner="$(caelestia_system_stat -L -c %u -- "$path" 2>/dev/null)" || return 1
    mode="$(caelestia_system_stat -L -c %a -- "$path" 2>/dev/null)" || return 1
    [[ "$owner" == "0" ]] || return 1
    (( (8#$mode & 0022) == 0 )) || return 1
    return 0
}

caelestia_sudo_is_mediated() {
    [[ "${CAELESTIA_SUDO_MEDIATED:-}" == "1" && -n "${CAELESTIA_SUDO_SHIM:-}" && -x "${CAELESTIA_SUDO_SHIM}" ]]
}

caelestia_sudo_bin() {
    if caelestia_sudo_is_mediated; then
        printf '%s\n' "$CAELESTIA_SUDO_SHIM"
        return 0
    fi
    if caelestia_trusted_executable /usr/bin/sudo; then
        printf '%s\n' /usr/bin/sudo
        return 0
    fi
    if caelestia_trusted_executable /bin/sudo; then
        printf '%s\n' /bin/sudo
        return 0
    fi
    return 1
}

caelestia_real_sudo() {
    local sudo_bin
    sudo_bin="$(caelestia_sudo_bin)" || return 1
    if caelestia_sudo_is_mediated; then
        "$sudo_bin" "$@" 9< <(printf '%s\n' "${CAELESTIA_SUDO_ENTRY_TOKEN:-}")
    else
        "$sudo_bin" "$@"
    fi
}

caelestia_find_askpass() {
    local helper
    for helper in /usr/bin/ksshaskpass /usr/lib/ssh/ksshaskpass /usr/libexec/ksshaskpass \
        /usr/bin/lxqt-openssh-askpass /usr/bin/x11-ssh-askpass /usr/bin/ssh-askpass; do
        if caelestia_trusted_executable "$helper"; then
            printf '%s\n' "$helper"
            return 0
        fi
    done
    return 1
}

caelestia_have_askpass() {
    [[ -n "${SUDO_ASKPASS:-}" ]] && caelestia_trusted_executable "$SUDO_ASKPASS"
}

caelestia_pkexec_bin() {
    if caelestia_trusted_executable /usr/bin/pkexec; then
        printf '%s\n' /usr/bin/pkexec
        return 0
    fi
    return 1
}

caelestia_sudo_method() {
    if [[ "$EUID" -eq 0 ]]; then
        printf 'root\n'
    elif caelestia_sudo_is_mediated; then
        printf 'mediated\n'
    elif caelestia_real_sudo -n true 2>/dev/null; then
        printf 'cached\n'
    elif caelestia_have_askpass; then
        printf 'askpass\n'
    elif [[ -t 0 ]]; then
        printf 'terminal\n'
    elif caelestia_pkexec_bin >/dev/null; then
        printf 'pkexec\n'
    else
        return 1
    fi
}

caelestia_sudo_run() {
    local method="$1" pkexec_bin
    shift
    case "$method" in
        root) "$@" ;;
        mediated) caelestia_real_sudo "$@" ;;
        cached) caelestia_real_sudo -n "$@" ;;
        askpass) caelestia_real_sudo -A "$@" ;;
        terminal) caelestia_real_sudo "$@" ;;
        pkexec)
            pkexec_bin="$(caelestia_pkexec_bin)" || return 1
            "$pkexec_bin" "$@"
            ;;
        *)
            return 1
            ;;
    esac
}

caelestia_prime_sudo() {
    if [[ "$EUID" -eq 0 || -n "${CAELESTIA_SUDO_PRIMED:-}" ]]; then
        return 0
    fi
    if caelestia_sudo_is_mediated; then
        export CAELESTIA_SUDO_PRIMED=1
        return 0
    fi

    if caelestia_real_sudo -n true 2>/dev/null; then
        export CAELESTIA_SUDO_PRIMED=1
        return 0
    fi

    if [[ ! -t 0 ]] && ! caelestia_have_askpass; then
        local found
        if found="$(caelestia_find_askpass)"; then
            export SUDO_ASKPASS="$found"
        fi
    fi

    local method
    if ! method="$(caelestia_sudo_method)"; then
        return 1
    fi
    if [[ "$method" == pkexec ]]; then
        return 0
    fi
    if ! caelestia_sudo_run "$method" -v; then
        return 1
    fi

    export CAELESTIA_SUDO_PRIMED=1

    (
        while kill -0 "$$" 2>/dev/null; do
            sleep 30
            caelestia_real_sudo -nv 2>/dev/null || true
        done
    ) >/dev/null 2>&1 &
    CAELESTIA_SUDO_KEEPALIVE_PID=$!
    export CAELESTIA_SUDO_KEEPALIVE_PID
    return 0
}

caelestia_stop_sudo_keepalive() {
    if [[ -n "${CAELESTIA_SUDO_KEEPALIVE_PID:-}" ]] && kill -0 "$CAELESTIA_SUDO_KEEPALIVE_PID" 2>/dev/null; then
        kill "$CAELESTIA_SUDO_KEEPALIVE_PID" 2>/dev/null || true
    fi
}

caelestia_run_trusted_script() {
    local script="$1" wrapper=""
    shift
    if caelestia_sudo_is_mediated; then
        wrapper="${CAELESTIA_SUDO_SHIM%/*}/step"
    fi
    if [[ -n "$wrapper" && -x "$wrapper" && -f "$wrapper" && ! -L "$wrapper" ]]; then
        "$wrapper" "$script" "$@" 9< <(printf '%s\n' "${CAELESTIA_SUDO_ENTRY_TOKEN:-}")
    else
        bash "$script" "$@"
    fi
}

caelestia_sudo() {
    if caelestia_sudo_is_mediated; then
        caelestia_real_sudo "$@"
        return
    fi
    if [[ "$EUID" -ne 0 ]] && ! caelestia_real_sudo -n true 2>/dev/null; then
        caelestia_prime_sudo || true
    fi

    local method
    if ! method="$(caelestia_sudo_method)"; then
        if declare -F err >/dev/null; then
            err "Cannot elevate privileges. Install ksshaskpass or pkexec, or run from a terminal."
        else
            echo "  [ERR]   Cannot elevate privileges." >&2
        fi
        return 1
    fi

    caelestia_sudo_run "$method" "$@"
}

caelestia_sudo_quiet() {
    if caelestia_sudo_is_mediated; then
        caelestia_real_sudo "$@"
        return
    fi
    local method
    method="$(caelestia_sudo_method)" || return 1
    case "$method" in
        terminal|pkexec) return 1 ;;
    esac
    caelestia_sudo_run "$method" "$@"
}

fi
