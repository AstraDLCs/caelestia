# Keep Powerlevel10k colors in step with the Caelestia scheme mode.
_caelestia_p10k_colors() {
    local scheme_file="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json" mode="dark" scheme=""
    [[ -r "$scheme_file" ]] || return 0
    scheme="$(<"$scheme_file")"
    [[ "$scheme" == *'"mode": "light"'* || "$scheme" == *'"mode":"light"'* ]] && mode="light"
    [[ "${_CAELESTIA_P10K_MODE:-}" == "$mode" ]] && return 0
    typeset -g _CAELESTIA_P10K_MODE="$mode"
    if [[ "$mode" == "light" ]]; then
        typeset -g POWERLEVEL9K_BACKGROUND='#f2e9e1'
        typeset -g POWERLEVEL9K_DIR_FOREGROUND='#907aa9'
        typeset -g POWERLEVEL9K_DIR_SHORTENED_FOREGROUND='#797593'
        typeset -g POWERLEVEL9K_DIR_ANCHOR_FOREGROUND='#d7827e'
        typeset -g POWERLEVEL9K_VCS_CLEAN_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_VCS_UNTRACKED_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_VCS_MODIFIED_FOREGROUND='#ea9d34'
        typeset -g POWERLEVEL9K_STATUS_OK_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_STATUS_OK_PIPE_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_STATUS_ERROR_FOREGROUND='#b4637a'
        typeset -g POWERLEVEL9K_STATUS_ERROR_SIGNAL_FOREGROUND='#b4637a'
        typeset -g POWERLEVEL9K_STATUS_ERROR_PIPE_FOREGROUND='#b4637a'
        typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_FOREGROUND='#797593'
        typeset -g POWERLEVEL9K_BACKGROUND_JOBS_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_CONTEXT_ROOT_FOREGROUND='#b4637a'
        typeset -g POWERLEVEL9K_CONTEXT_{REMOTE,REMOTE_SUDO}_FOREGROUND='#ea9d34'
        typeset -g POWERLEVEL9K_CONTEXT_FOREGROUND='#ea9d34'
        typeset -g POWERLEVEL9K_TIME_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_OS_ICON_FOREGROUND='#d7827e'
        typeset -g POWERLEVEL9K_PROMPT_CHAR_OK_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#56949f'
        typeset -g POWERLEVEL9K_PROMPT_CHAR_ERROR_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#b4637a'
        typeset -g POWERLEVEL9K_MULTILINE_FIRST_PROMPT_GAP_FOREGROUND='#9893a5'
        typeset -g POWERLEVEL9K_CONTEXT_PREFIX='%F{#9893a5}with '
        typeset -g POWERLEVEL9K_VCS_PREFIX='%F{#9893a5}on '
        typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_PREFIX='%F{#9893a5}took '
        typeset -g POWERLEVEL9K_TIME_PREFIX='%F{#9893a5}at '
        typeset -g POWERLEVEL9K_LEFT_SUBSEGMENT_SEPARATOR='%F{#9893a5}|'
        typeset -g POWERLEVEL9K_RIGHT_SUBSEGMENT_SEPARATOR='%F{#9893a5}|'
    else
        typeset -g POWERLEVEL9K_BACKGROUND='#26233a'
        typeset -g POWERLEVEL9K_DIR_FOREGROUND='#c4a7e7'
        typeset -g POWERLEVEL9K_DIR_SHORTENED_FOREGROUND='#908caa'
        typeset -g POWERLEVEL9K_DIR_ANCHOR_FOREGROUND='#ebbcba'
        typeset -g POWERLEVEL9K_VCS_CLEAN_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_VCS_UNTRACKED_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_VCS_MODIFIED_FOREGROUND='#f6c177'
        typeset -g POWERLEVEL9K_STATUS_OK_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_STATUS_OK_PIPE_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_STATUS_ERROR_FOREGROUND='#eb6f92'
        typeset -g POWERLEVEL9K_STATUS_ERROR_SIGNAL_FOREGROUND='#eb6f92'
        typeset -g POWERLEVEL9K_STATUS_ERROR_PIPE_FOREGROUND='#eb6f92'
        typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_FOREGROUND='#908caa'
        typeset -g POWERLEVEL9K_BACKGROUND_JOBS_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_CONTEXT_ROOT_FOREGROUND='#eb6f92'
        typeset -g POWERLEVEL9K_CONTEXT_{REMOTE,REMOTE_SUDO}_FOREGROUND='#f6c177'
        typeset -g POWERLEVEL9K_CONTEXT_FOREGROUND='#f6c177'
        typeset -g POWERLEVEL9K_TIME_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_OS_ICON_FOREGROUND='#ebbcba'
        typeset -g POWERLEVEL9K_PROMPT_CHAR_OK_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#9ccfd8'
        typeset -g POWERLEVEL9K_PROMPT_CHAR_ERROR_{VIINS,VICMD,VIVIS,VIOWR}_FOREGROUND='#eb6f92'
        typeset -g POWERLEVEL9K_MULTILINE_FIRST_PROMPT_GAP_FOREGROUND='#6e6a86'
        typeset -g POWERLEVEL9K_CONTEXT_PREFIX='%F{#6e6a86}with '
        typeset -g POWERLEVEL9K_VCS_PREFIX='%F{#6e6a86}on '
        typeset -g POWERLEVEL9K_COMMAND_EXECUTION_TIME_PREFIX='%F{#6e6a86}took '
        typeset -g POWERLEVEL9K_TIME_PREFIX='%F{#6e6a86}at '
        typeset -g POWERLEVEL9K_LEFT_SUBSEGMENT_SEPARATOR='%F{#6e6a86}|'
        typeset -g POWERLEVEL9K_RIGHT_SUBSEGMENT_SEPARATOR='%F{#6e6a86}|'
    fi
}
if (( ${precmd_functions[(I)_caelestia_p10k_colors]} == 0 )); then
    precmd_functions=(_caelestia_p10k_colors $precmd_functions)
fi
