#!/usr/bin/env bash
# Helpers the uninstaller uses to tell pre-install state from Caelestia's own output and
# undo what the installer changed outside the selected backup.
if [[ -z "${CAELESTIA_UNINSTALL_STATE_SOURCED:-}" ]]; then
CAELESTIA_UNINSTALL_STATE_SOURCED=1

# A backup that already had Caelestia's theme or shortcuts is a snapshot of an installed
# desktop, not of what the desktop looked like before the install. Restoring one of those
# puts Caelestia's decoration and disabled shortcuts back after the uninstall.
backup_looks_themed() {
    local bdir="$1"
    [[ -n "$bdir" && -d "$bdir" ]] || return 1
    [[ -f "$bdir/update-backup" ]] && return 0
    [[ -d "$bdir/.config/caelestia" ]] && return 0
    grep -qE '^[[:space:]]*(library[[:space:]]*=[[:space:]]*org\.kde\.darkly|theme[[:space:]]*=[[:space:]]*@darkly|kwin4_effect_shapecornersEnabled[[:space:]]*=[[:space:]]*true)' \
        "$bdir/.config/kwinrc" 2>/dev/null && return 0
    grep -qE '^[[:space:]]*\[Round-Corners\]' "$bdir/.config/kwinrc" 2>/dev/null && return 0
    grep -qE '^[[:space:]]*(widgetStyle[[:space:]]*=[[:space:]]*Darkly|ColorScheme[[:space:]]*=[[:space:]]*(Matugen|Darkly))' \
        "$bdir/.config/kdeglobals" 2>/dev/null && return 0
    grep -qE '^[[:space:]]*name[[:space:]]*=[[:space:]]*(darkly|caelestia)' \
        "$bdir/.config/plasmarc" 2>/dev/null && return 0
    return 1
}

# Newest first by the backup directory's timestamp name, regardless of which checkout
# root it came from.
list_backup_dirs() {
    local root dir
    local -a entries=()

    for root in "$@"; do
        [[ -d "$root" ]] || continue
        while IFS= read -r -d '' dir; do
            entries+=("${dir##*/}"$'\t'"$dir")
        done < <(find "$root" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*_[0-9]*' -print0 2>/dev/null)
    done

    if (( ${#entries[@]} > 0 )); then
        printf '%s\n' "${entries[@]}" | sort -r | cut -f2-
    fi
}

find_preinstall_backup() {
    local bdir

    for bdir in "$@"; do
        [[ -f "$bdir/update-backup" ]] && continue
        backup_looks_themed "$bdir" && continue
        if [[ -f "$bdir/install-backup" ]]; then
            printf '%s\n' "$bdir"
            return 0
        fi
    done

    for bdir in "$@"; do
        [[ -f "$bdir/update-backup" ]] && continue
        backup_looks_themed "$bdir" && continue
        if [[ -f "$bdir/previous_shell.txt" || -d "$bdir/shellrc" || -d "$bdir/local" ]]; then
            printf '%s\n' "$bdir"
            return 0
        fi
    done

    return 1
}

decoration_plugin_available() {
    local lib="${1#@}" root dir
    case "$lib" in
        "" | org.kde.breeze)
            return 0
            ;;
    esac
    for root in /usr/lib/qt6/plugins /usr/lib64/qt6/plugins /usr/local/lib/qt6/plugins \
        /usr/local/lib64/qt6/plugins \
        /usr/lib/x86_64-linux-gnu/qt6/plugins /usr/lib/aarch64-linux-gnu/qt6/plugins \
        /usr/lib/arm-linux-gnueabihf/qt6/plugins \
        "${HOME}/.local/lib/qt6/plugins" "${HOME}/.local/lib64/qt6/plugins"; do
        for dir in org.kde.kdecoration3 org.kde.kdecoration2; do
            [[ -f "$root/$dir/$lib.so" ]] && return 0
        done
    done
    return 1
}

konsole_state_value() {
    local state_file="$1" key="$2"
    [[ -f "$state_file" ]] || return 0
    awk -F= -v k="$key" '$1 == k { print $2; exit }' "$state_file" 2>/dev/null
}

restore_konsole() {
    local source_dir="${1:-}"
    local state_file=""
    local durable_state="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/konsole.state"
    local pre_konsolerc pre_dir status=0

    if [[ -n "$source_dir" && -f "$source_dir/konsole.state" ]]; then
        state_file="$source_dir/konsole.state"
    elif [[ -f "$durable_state" ]]; then
        state_file="$durable_state"
    fi

    pre_konsolerc="$(konsole_state_value "$state_file" konsolerc)"
    pre_dir="$(konsole_state_value "$state_file" dir)"

    if [[ -n "$source_dir" && -f "$source_dir/.config/konsolerc" ]]; then
        if cp "$source_dir/.config/konsolerc" "$HOME/.config/konsolerc"; then
            ok "Restored konsolerc from backup"
        else
            warn "Failed to restore ~/.config/konsolerc from backup"
            status=1
        fi
    elif [[ -z "$pre_konsolerc" || "$pre_konsolerc" == "missing" ]] && [[ -n "$source_dir" || -f "$durable_state" ]]; then
        if [[ -f "$HOME/.config/konsolerc" ]] && grep -q '^DefaultProfile=Profile 1\.profile$' "$HOME/.config/konsolerc" 2>/dev/null; then
            rm -f "$HOME/.config/konsolerc"
            ok "Removed the installer-created ~/.config/konsolerc"
        fi
    fi

    if [[ -n "$source_dir" && -d "$source_dir/local/konsole" ]]; then
        rm -rf "$HOME/.local/share/konsole"
        if cp -R "$source_dir/local/konsole" "$HOME/.local/share/konsole"; then
            ok "Restored ~/.local/share/konsole from backup"
        else
            warn "Failed to restore ~/.local/share/konsole from backup"
            status=1
        fi
    elif [[ -z "$pre_dir" || "$pre_dir" == "missing" ]] && [[ -n "$source_dir" || -f "$durable_state" ]]; then
        local profile="$HOME/.local/share/konsole/Profile 1.profile"
        if [[ -f "$profile" ]] && grep -q '^Name=Profile 1$' "$profile" 2>/dev/null; then
            rm -f "$profile"
            ok "Removed the installer-created Konsole profile"
        fi
        rmdir "$HOME/.local/share/konsole" 2>/dev/null || true
    fi

    return "$status"
}

fi
