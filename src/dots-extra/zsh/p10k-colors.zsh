# shellcheck disable=SC2148,SC2206
# Keep Powerlevel10k colors in step with the Caelestia scheme mode.
_caelestia_p10k_colors() {
    [[ -n "${POWERLEVEL9K_MODE:-}" ]] || return 0
    local scheme_file="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json" mode="dark" scheme=""
    local -A c
    if [[ -r "$scheme_file" ]]; then
        scheme="$(<"$scheme_file")"
        [[ "$scheme" == *'"mode": "light"'* || "$scheme" == *'"mode":"light"'* ]] && mode="light"
    else
        return 0
    fi
    if [[ "$mode" == "light" ]]; then
        c=([bg]='#f2e9e1' [dir]='#907aa9' [dim]='#797593' [anchor]='#d7827e'
            [green]='#56949f' [yellow]='#ea9d34' [red]='#b4637a' [muted]='#9893a5')
    else
        c=([bg]='#26233a' [dir]='#c4a7e7' [dim]='#908caa' [anchor]='#ebbcba'
            [green]='#9ccfd8' [yellow]='#f6c177' [red]='#eb6f92' [muted]='#6e6a86')
    fi
    [[ "${_CAELESTIA_P10K_MODE:-}" == "$mode" && "${POWERLEVEL9K_BACKGROUND:-}" == "${c[bg]}" ]] && return 0
    typeset -g _CAELESTIA_P10K_MODE="$mode" POWERLEVEL9K_BACKGROUND="${c[bg]}"
    local -a settings=(
        DIR_FOREGROUND=dir DIR_SHORTENED_FOREGROUND=dim DIR_ANCHOR_FOREGROUND=anchor
        VCS_CLEAN_FOREGROUND=green VCS_UNTRACKED_FOREGROUND=green VCS_MODIFIED_FOREGROUND=yellow
        STATUS_OK_FOREGROUND=green STATUS_OK_PIPE_FOREGROUND=green
        STATUS_ERROR_FOREGROUND=red STATUS_ERROR_SIGNAL_FOREGROUND=red STATUS_ERROR_PIPE_FOREGROUND=red
        COMMAND_EXECUTION_TIME_FOREGROUND=dim BACKGROUND_JOBS_FOREGROUND=green
        CONTEXT_ROOT_FOREGROUND=red CONTEXT_REMOTE_FOREGROUND=yellow CONTEXT_REMOTE_SUDO_FOREGROUND=yellow
        CONTEXT_FOREGROUND=yellow TIME_FOREGROUND=green OS_ICON_FOREGROUND=anchor
        MULTILINE_FIRST_PROMPT_GAP_FOREGROUND=muted
    )
    local state
    for state in VIINS VICMD VIVIS VIOWR; do
        settings+=("PROMPT_CHAR_OK_${state}_FOREGROUND=green" "PROMPT_CHAR_ERROR_${state}_FOREGROUND=red")
    done
    local entry name role
    for entry in "${settings[@]}"; do
        name="${entry%%=*}" role="${entry#*=}"
        typeset -g "POWERLEVEL9K_${name}=${c[$role]}"
    done
    local prefix="%F{${c[muted]}}"
    typeset -g POWERLEVEL9K_CONTEXT_PREFIX="${prefix}with "         POWERLEVEL9K_VCS_PREFIX="${prefix}on "         POWERLEVEL9K_COMMAND_EXECUTION_TIME_PREFIX="${prefix}took "         POWERLEVEL9K_TIME_PREFIX="${prefix}at "         POWERLEVEL9K_LEFT_SUBSEGMENT_SEPARATOR="${prefix}|"         POWERLEVEL9K_RIGHT_SUBSEGMENT_SEPARATOR="${prefix}|"
}
if [[ " ${precmd_functions[*]} " != *" _caelestia_p10k_colors "* ]]; then
    precmd_functions=(_caelestia_p10k_colors $precmd_functions)
fi
