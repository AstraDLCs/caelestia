if [[ -o interactive ]]; then
    # Greeting
    if command -v fastfetch >/dev/null 2>&1; then
        scheme_file="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json"
        if [[ -r "$scheme_file" ]] &&
            grep -Eq '"mode"[[:space:]]*:[[:space:]]*"dark"' "$scheme_file" &&
            [[ -f "$HOME/.config/fastfetch/rose-pine.jsonc" ]]; then
            fastfetch -c "$HOME/.config/fastfetch/rose-pine.jsonc"
        elif [[ -r "$scheme_file" ]] &&
            grep -Eq '"mode"[[:space:]]*:[[:space:]]*"light"' "$scheme_file" &&
            [[ -f "$HOME/.config/fastfetch/rose-pine-dawn.jsonc" ]]; then
            fastfetch -c "$HOME/.config/fastfetch/rose-pine-dawn.jsonc"
        else
            fastfetch
        fi
        unset scheme_file
    fi

    # Direnv + Zoxide
    command -v direnv >/dev/null 2>&1 && eval "$(direnv hook zsh)"
    command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh --cmd cd)"

    # Better ls
    command -v eza >/dev/null 2>&1 && alias ls='eza --icons --group-directories-first -1'

    # Aliases
    alias lg='lazygit'
    alias gd='git diff'
    alias ga='git add .'
    alias gc='git commit -am'
    alias gl='git log'
    alias gs='git status'
    alias gst='git stash'
    alias gsp='git stash pop'
    alias gp='git push'
    alias gpl='git pull'
    alias gsw='git switch'
    alias gsm='git switch main'
    alias gb='git branch'
    alias gbd='git branch -d'
    alias gco='git checkout'
    alias gsh='git show'

    alias l='ls'
    alias ll='ls -l'
    alias la='ls -a'
    alias lla='ls -la'

    # Custom colors
    if [[ -t 1 ]]; then
        cat ~/.cache/caelestia/terminal-sequences 2>/dev/null
    fi

    [[ ! -f "$HOME/.config/caelestia/p10k-colors.zsh" ]] || source "$HOME/.config/caelestia/p10k-colors.zsh"
fi
