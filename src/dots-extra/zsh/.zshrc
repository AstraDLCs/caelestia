if [[ -o interactive ]]; then
    # Greeting
    print -rP '%F{blue}     ______           __          __  _       '
    print -rP '%F{blue}    / ____/___ ____  / /__  _____/ /_(_)___ _ '
    print -rP '%F{blue}   / /   / __ `/ _ \/ / _ \/ ___/ __/ / __ `/ '
    print -rP '%F{blue}  / /___/ /_/ /  __/ /  __(__  ) /_/ / /_/ /  '
    print -rP '%F{blue}  \____/\__,_/\___/_/\___/____/\__/_/\__,_/   '
    print -rP '%f'
    command -v fastfetch >/dev/null 2>&1 && fastfetch --key-padding-left 5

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
fi
