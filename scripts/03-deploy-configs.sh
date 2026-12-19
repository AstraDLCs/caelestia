#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/install-kind.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/kde-backup.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/log.sh"

BUNDLE_DIR="${BUNDLE_DIR:?BUNDLE_DIR not set}"
SRC_DIR="$BUNDLE_DIR/src"
DOTS_DIR="$SRC_DIR/dots"
EXTRA_DIR="$SRC_DIR/dots-extra"
DEFAULT_SHELL="${DEFAULT_SHELL:-zsh}"
if [[ -z "${INSTALL_FISH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "fish" ]]; then INSTALL_FISH=true; else INSTALL_FISH=false; fi
fi
if [[ -z "${INSTALL_ZSH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "zsh" ]]; then INSTALL_ZSH=true; else INSTALL_ZSH=false; fi
fi
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde"
DEPLOYED_DIR="$CACHE_DIR/deployed"
# State the uninstaller needs even when the user declines to restore a backup or the
# backup directory is gone. Recorded on the first install and never overwritten by a
# later install or update, which would capture the Caelestia state instead.
DURABLE_STATE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia"
# BACKUP_DIR is the caller's (caelestia-update names one per run); with none, every run
# takes its own snapshot. A fresh install reuses the snapshot 00-backup-themes just made,
# so the uninstaller has one complete pre-install restore point; an update takes its own.
BACKUP_DIR="${BACKUP_DIR:-}"
BACKUP_SHARED=0
BACKUP_IS_INSTALL=0
if [[ -z "$BACKUP_DIR" ]]; then
    if [[ "${CAELESTIA_FRESH_INSTALL:-0}" == "1" ]] && ! install_is_packaged && [[ -s "$CACHE_DIR/backup-dir.txt" ]]; then
        BACKUP_DIR="$(cat "$CACHE_DIR/backup-dir.txt" 2>/dev/null || true)"
        if [[ -n "$BACKUP_DIR" && -d "$BACKUP_DIR" ]]; then
            BACKUP_SHARED=1
            BACKUP_IS_INSTALL=1
        else
            BACKUP_DIR=""
        fi
    fi
    if [[ -z "$BACKUP_DIR" ]]; then
        if install_is_packaged; then
            BACKUP_DIR="$CACHE_DIR/backups/$(date +%Y%m%d_%H%M%S)"
            BACKUP_IS_INSTALL=1
        else
            BACKUP_DIR="$BUNDLE_DIR/backups/$(date +%Y%m%d_%H%M%S)"
        fi
        if [[ "${CAELESTIA_FRESH_INSTALL:-0}" == "1" ]]; then
            BACKUP_IS_INSTALL=1
        fi
        mkdir -p "$BACKUP_DIR"
        if [[ "$BACKUP_IS_INSTALL" -eq 1 ]]; then
            printf 'install\n' > "$BACKUP_DIR/install-backup"
        else
            printf 'update\n' > "$BACKUP_DIR/update-backup"
        fi
    fi
fi
if [[ "$BACKUP_SHARED" -eq 0 ]]; then
    backup_kde_configs "$BACKUP_DIR" || warn "Could not copy the KDE configuration files into the backup."
fi

# Snapshots are only useful as a history, so the ones this project keeps are bounded:
prune_old_snapshots() {
    local root="${1%/}" keep=5
    local -a snapshots
    local index

    [[ -d "$root" ]] || return 0
    shopt -s nullglob
    snapshots=( "$root"/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]_[0-9][0-9][0-9][0-9][0-9][0-9] )
    shopt -u nullglob

    for ((index = 0; index < ${#snapshots[@]} - keep; index++)); do
        [[ "${snapshots[$index]}" == "${BACKUP_DIR%/}" ]] && continue
        rm -rf -- "${snapshots[$index]}"
    done
}

echo
echo ""
info "Deploying configuration files"
echo ""

mkdir -p "$BACKUP_DIR"
mkdir -p "$DEPLOYED_DIR"
prune_old_snapshots "$(dirname -- "$BACKUP_DIR")"

if [[ ! -d "$DOTS_DIR" ]] || [[ -z "$(ls -A "$DOTS_DIR" 2>/dev/null)" ]]; then
    if install_is_packaged; then
        die "Missing dotfiles in $DOTS_DIR. The package should have installed them; reinstall it."
    fi
    die "Missing src/dots content. Run: bash \"$BUNDLE_DIR/scripts/02a-submodules.sh\""
fi

info "Recording previous login shell..."
getent passwd "$(id -un)" | cut -d: -f7 > "$BACKUP_DIR/previous_shell.txt"
if [[ "$BACKUP_IS_INSTALL" -eq 1 ]] && [[ ! -f "$DURABLE_STATE_DIR/previous_shell.txt" ]]; then
    mkdir -p "$DURABLE_STATE_DIR"
    cp "$BACKUP_DIR/previous_shell.txt" "$DURABLE_STATE_DIR/previous_shell.txt" 2>/dev/null || true
fi

info "Backing up pre-install configs..."
mkdir -p "$BACKUP_DIR/shellrc" "$BACKUP_DIR/.config" "$BACKUP_DIR/local"

for cfg in btop fastfetch fish kitty micro thunar; do
    if [[ -e "$HOME/.config/$cfg" ]]; then
        cp -a "$HOME/.config/$cfg" "$BACKUP_DIR/.config/$cfg" 2>/dev/null || true
    fi
done

if [[ -f "$HOME/.config/konsolerc" ]]; then
    cp -a "$HOME/.config/konsolerc" "$BACKUP_DIR/.config/konsolerc" 2>/dev/null || true
fi
if [[ -d "$HOME/.local/share/konsole" ]]; then
    cp -a "$HOME/.local/share/konsole" "$BACKUP_DIR/local/konsole" 2>/dev/null || true
fi

# Record whether the files the shell tweak may create existed before the install, so an
# uninstall can remove the ones it created rather than leaving a fish/zsh-only profile.
{
    if [[ -f "$HOME/.config/konsolerc" ]]; then printf 'konsolerc=present\n'; else printf 'konsolerc=missing\n'; fi
    if [[ -d "$HOME/.local/share/konsole" ]]; then printf 'dir=present\n'; else printf 'dir=missing\n'; fi
} > "$BACKUP_DIR/konsole.state"
if [[ "$BACKUP_IS_INSTALL" -eq 1 ]] && [[ ! -f "$DURABLE_STATE_DIR/konsole.state" ]]; then
    mkdir -p "$DURABLE_STATE_DIR"
    cp "$BACKUP_DIR/konsole.state" "$DURABLE_STATE_DIR/konsole.state" 2>/dev/null || true
fi

backup_shell_rc() {
    local src="$1"
    local key="$2"
    if [[ -f "$src" ]]; then
        cp "$src" "$BACKUP_DIR/shellrc/$key"
        printf 'present\n' > "$BACKUP_DIR/shellrc/$key.state"
    else
        printf 'missing\n' > "$BACKUP_DIR/shellrc/$key.state"
    fi
}

backup_shell_rc "$HOME/.bashrc" "bashrc"
backup_shell_rc "$HOME/.zshrc" "zshrc"
backup_shell_rc "$HOME/.config/fish/config.fish" "fish_config"

config_checksum() {
    local path="$1"

    if [[ ! -e "$path" ]]; then
        printf 'missing\n'
        return
    fi

    if [[ -d "$path" ]]; then
        (
            cd "$path"
            find . -type f -print0 | sort -z | while IFS= read -r -d '' file; do
                sha256sum "$file"
            done
        ) | sha256sum | awk '{print $1}'
    else
        sha256sum "$path" | awk '{print $1}'
    fi
}

deploy_config() {
    local config="$1"
    local source="$2"
    local target="$HOME/.config/$config"
    local stamp="$DEPLOYED_DIR/$config.sha256"

    if [[ ! -d "$source" ]]; then
        return
    fi

    if [[ -e "$target" ]]; then
        local current expected
        current="$(config_checksum "$target")"
        expected=""
        if [[ -f "$stamp" ]]; then
            expected="$(<"$stamp")"
        fi

        if [[ -n "$expected" && "$current" != "$expected" ]]; then
            skip "Preserving locally modified config: $config"
            echo "           Backup: $BACKUP_DIR/.config/$config"
            return
        fi
    fi

    rm -rf "$target"
    cp -a "$source" "$target"
    config_checksum "$target" > "$stamp"
    echo "    Deployed: $config"
}

info "Deploying Caelestia configs..."
for config in btop kitty micro; do
    deploy_config "$config" "$DOTS_DIR/$config"
done

if [[ "${INSTALL_THUNAR:-false}" == "true" ]]; then
    thunar_source="$DOTS_DIR/thunar"
    thunar_target="$HOME/.config/thunar"
    if [[ -d "$thunar_source" ]]; then
        mkdir -p "$thunar_target"
        for file in thunar-volman.xml uca.xml; do
            if [[ -f "$thunar_source/$file" ]]; then
                cp "$thunar_source/$file" "$thunar_target/$file"
                echo "    Deployed: thunar/$file"
            else
                warn "Missing optional Thunar file: thunar/$file"
            fi
        done
    else
        warn "Thunar integration files unavailable in src/dots/thunar"
    fi
else
    skip "Thunar integration files disabled by user choice"
fi

deploy_file() {
    local label="$1"
    local source="$2"
    local target="$3"
    local backup="${4:-$BACKUP_DIR/.config/$1}"
    local stamp="$DEPLOYED_DIR/$label.sha256"

    if [[ ! -f "$source" ]]; then
        return
    fi

    mkdir -p "$(dirname -- "$target")"

    if [[ -e "$target" ]]; then
        local current expected
        current="$(config_checksum "$target")"
        expected=""
        if [[ -f "$stamp" ]]; then
            expected="$(<"$stamp")"
        fi

        if [[ -n "$expected" && "$current" != "$expected" ]]; then
            skip "Preserving locally modified config: $label"
            echo "           Backup: $backup"
            return
        fi
    fi

    cp -f "$source" "$target"
    config_checksum "$target" > "$stamp"
    echo "    Deployed: $label"
}

info "Deploying extra configs..."
for config in fish fastfetch; do
    if [[ "$config" == "fish" && "$INSTALL_FISH" != "true" ]]; then
        skip "fish config deployment disabled by user choice"
        continue
    fi

    deploy_config "$config" "$EXTRA_DIR/$config"
done

if [[ "$INSTALL_ZSH" == "true" ]]; then
    deploy_file "zshrc" "$EXTRA_DIR/zsh/.zshrc" "$HOME/.zshrc" "$BACKUP_DIR/shellrc/zshrc"
else
    skip "zsh config deployment disabled by user choice"
fi

for theme in rose-pine.colorscheme rose-pine-dawn.colorscheme; do
    deploy_file "$theme" \
        "$EXTRA_DIR/konsole/$theme" \
        "$HOME/.local/share/konsole/$theme" \
        "$BACKUP_DIR/local/konsole/$theme"
done

deploy_file "p10k-colors.zsh" \
    "$EXTRA_DIR/zsh/p10k-colors.zsh" \
    "$HOME/.config/caelestia/p10k-colors.zsh" \
    "$BACKUP_DIR/shellrc/p10k-colors.zsh"

if [[ -f "$HOME/.config/starship.toml" ]]; then
    mkdir -p "$BACKUP_DIR/.config"
    cp "$HOME/.config/starship.toml" "$BACKUP_DIR/.config/starship.toml"
fi

deploy_file "starship.toml" "$DOTS_DIR/starship.toml" "$HOME/.config/starship.toml"

info "Deploying bridge files (bin, applications, systemd, kwin script)..."
mkdir -p \
    "$HOME/.local/bin" \
    "$HOME/.local/share/applications" \
    "$HOME/.config/systemd/user" \
    "$HOME/.local/share/kwin/scripts"

if [[ -d "$SRC_DIR/bin" ]]; then
    for file in "$SRC_DIR/bin/"*; do
        if [[ ! "$file" == *.cpp && ! "$file" == *CMakeLists.txt && ! -d "$file" ]]; then
            cp --remove-destination "$file" "$HOME/.local/bin/" 2>/dev/null || true
        fi
    done
fi

update-desktop-database "$HOME/.local/share/applications/" 2>/dev/null || true
ok "Bridge files deployed."

ok "Config deployment complete."
