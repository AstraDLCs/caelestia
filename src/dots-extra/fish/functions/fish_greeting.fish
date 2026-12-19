function fish_greeting
    if command -q fastfetch
        set -l scheme_file "$HOME/.local/state/caelestia/scheme.json"
        if set -q XDG_STATE_HOME; and test -n "$XDG_STATE_HOME"
            set scheme_file "$XDG_STATE_HOME/caelestia/scheme.json"
        end
        set -l rose_pine "$HOME/.config/fastfetch/rose-pine.jsonc"
        set -l rose_pine_dawn "$HOME/.config/fastfetch/rose-pine-dawn.jsonc"
        if test -r "$scheme_file"; and grep -Eq '"mode"[[:space:]]*:[[:space:]]*"dark"' "$scheme_file"; and test -f "$rose_pine"
            fastfetch -c "$rose_pine"
        else if test -r "$scheme_file"; and grep -Eq '"mode"[[:space:]]*:[[:space:]]*"light"' "$scheme_file"; and test -f "$rose_pine_dawn"
            fastfetch -c "$rose_pine_dawn"
        else
            fastfetch
        end
    end
end
