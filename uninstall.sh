#!/usr/bin/env bash

set -uo pipefail

BUNDLE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LIB_DIR="$BUNDLE_DIR/scripts/lib"

source "$LIB_DIR/log.sh"
source "$LIB_DIR/packages.sh"
source "$LIB_DIR/panels.sh"
source "$LIB_DIR/privileges.sh"
source "$LIB_DIR/install-fs.sh"
source "$BUNDLE_DIR/scripts/lib/kwin-rules.sh"
source "$LIB_DIR/selection.sh"

section() {
    local title="$1"
    echo
    echo "-------------------------------------------------------------"
    echo "  $title"
    echo "-------------------------------------------------------------"
}

if [[ "$BASE_DISTRO" == "unknown" ]]; then
    echo "Could not detect distribution. Select base:"
    echo "  1) Arch-based   2) Fedora-based   3) Debian-based   4) Exit"
    read -r -p "Choice [1-4]: " _dc
    case "$_dc" in
        1) BASE_DISTRO="arch" ;;
        2) BASE_DISTRO="fedora" ;;
        3) BASE_DISTRO="debian" ;;
        *) die "Exiting." ;;
    esac
fi

cat << 'EOF'
   _____            _           _   _
  / ____|          | |         | | (_)
 | |     __ _  ___ | | ___  ___| |_ _  __ _
 | |    / _` |/ _ \| |/ _ \/ __| __| |/ _` |
 | |___| (_| | (_) | |  __/\__ \ |_| | (_| |
  \_____\__,_|\___/|_|\___||___/\__|_|\__,_|
EOF
echo "+------------------------------------------------------------------+"
echo "|                       CAELESTIA UNINSTALLER                       |"
echo "+------------------------------------------------------------------+"
echo
echo " This will remove Caelestia shell files and configs."
echo " Backups from this checkout or ~/caelestia-kde can be restored during uninstall."
echo

caelestia_prime_sudo || die "Failed to obtain sudo privileges."
trap 'caelestia_stop_sudo_keepalive; true' EXIT

echo
read -r -p "Are you sure you want to uninstall Caelestia? [y/N]: " _confirm
[[ "${_confirm,,}" == "y" || "${_confirm,,}" == "yes" ]] || die "Uninstall cancelled."

echo
echo "Remove installed packages as well? This will uninstall"
echo "tools like eza, btop, fastfetch, and others."
read -r -p "Remove packages? [y/N]: " _remove_pkgs
REMOVE_PACKAGES=false
[[ "${_remove_pkgs,,}" == "y" || "${_remove_pkgs,,}" == "yes" ]] && REMOVE_PACKAGES=true

SELECTED_BACKUP=""
SELECTED_KNSV=""
KONSAVE_BIN=""
THEME_RESTORED_FROM_BACKUP="false"
PREVIOUS_LOOKANDFEEL=""
SHELL_RC_RESTORED="false"
PREINSTALL_BACKUP=""
UNDO_BACKUP=""
KWINRC_RESTORED="false"
THEME_RESTORED_FROM_THEMED_BACKUP="false"

# A backup that already had Caelestia's theme or shortcuts is a snapshot of an installed
# desktop, not of what the desktop looked like before the install. Restoring one of those
# puts Caelestia's decoration and disabled shortcuts back after the uninstall.
backup_looks_themed() {
    local bdir="$1"
    [[ -n "$bdir" && -d "$bdir" ]] || return 1
    [[ -f "$bdir/update-backup" ]] && return 0
    [[ -d "$bdir/.config/caelestia" ]] && return 0
    grep -qE '^[[:space:]]*(library[[:space:]]*=[[:space:]]*org\.kde\.darkly|theme[[:space:]]*=[[:space:]]*@darkly)' \
        "$bdir/.config/kwinrc" 2>/dev/null && return 0
    grep -qE '^[[:space:]]*(widgetStyle[[:space:]]*=[[:space:]]*Darkly|ColorScheme[[:space:]]*=[[:space:]]*(Matugen|Darkly))' \
        "$bdir/.config/kdeglobals" 2>/dev/null && return 0
    grep -qE '^[[:space:]]*name[[:space:]]*=[[:space:]]*(darkly|caelestia)' \
        "$bdir/.config/plasmarc" 2>/dev/null && return 0
    return 1
}

add_backup_root() {
    local root="$1" existing
    [[ -n "$root" && -d "$root" ]] || return 0
    for existing in "${backup_roots[@]}"; do
        [[ "$existing" == "$root" ]] && return 0
    done
    backup_roots+=("$root")
}

backup_roots=()
add_backup_root "$BUNDLE_DIR/backups"
add_backup_root "$HOME/caelestia-kde/backups"
recorded_checkout="$(cat "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia/.checkout" 2>/dev/null || true)"
add_backup_root "$recorded_checkout/backups"

if [[ ${#backup_roots[@]} -gt 0 ]]; then
    mapfile -t backups < <(find "${backup_roots[@]}" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*_[0-9]*' 2>/dev/null | sort -r)
    if [[ ${#backups[@]} -gt 0 ]]; then
        echo
        echo "Available backups to restore from:"
        for i in "${!backups[@]}"; do
            bdir="${backups[$i]}"
            bname="$(basename "$bdir")"
            formatted_date=$(echo "$bname" | sed 's/\([0-9]\{4\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)_\([0-9]\{2\}\)\([0-9]\{2\}\)\([0-9]\{2\}\)/\1-\2-\3 \4:\5:\6/')

            tag=""
            if [[ -f "$bdir/install-backup" ]]; then
                tag=" [install]"
                backup_looks_themed "$bdir" && tag="${tag} [caelestia state]"
            elif [[ -f "$bdir/update-backup" ]]; then
                tag=" [update]"
            fi
            knsv_file="$(find "$bdir" -maxdepth 1 -type f -name '*.knsv' | head -n 1)"
            if [[ -n "$knsv_file" ]]; then
                tag="${tag} [konsave]"
            fi

            if [[ -f "$bdir/previous_shell.txt" ]]; then
                prev_shell="$(cat "$bdir/previous_shell.txt")"
                prev_shell_name="$(basename "$prev_shell")"
                tag="${tag} [Shell: ${prev_shell_name}]"
            fi

            echo "  $((i+1))) $formatted_date$tag"
        done
        echo "  0) None (Do not restore from backup)"

        PREINSTALL_BACKUP=""
        for bdir in "${backups[@]}"; do
            [[ -f "$bdir/update-backup" ]] && continue
            backup_looks_themed "$bdir" && continue
            if [[ -f "$bdir/install-backup" ]]; then
                PREINSTALL_BACKUP="$bdir"
                break
            fi
        done
        if [[ -z "$PREINSTALL_BACKUP" ]]; then
            for bdir in "${backups[@]}"; do
                [[ -f "$bdir/update-backup" ]] && continue
                backup_looks_themed "$bdir" && continue
                if [[ -f "$bdir/previous_shell.txt" || -d "$bdir/shellrc" || -d "$bdir/local" ]]; then
                    PREINSTALL_BACKUP="$bdir"
                    break
                fi
            done
        fi

        default_sel=1
        for i in "${!backups[@]}"; do
            if [[ -n "$PREINSTALL_BACKUP" && "${backups[$i]}" == "$PREINSTALL_BACKUP" ]]; then
                default_sel=$((i + 1))
                break
            fi
            if [[ -f "${backups[$i]}/install-backup" ]] && ! backup_looks_themed "${backups[$i]}"; then
                default_sel=$((i + 1))
                break
            fi
        done

        while true; do
            read -r -p "Select a backup to restore [$default_sel]: " _bsel
            _bsel="${_bsel:-$default_sel}"
            if [[ "$_bsel" == "0" ]]; then
                SELECTED_BACKUP=""
                break
            elif [[ "$_bsel" =~ ^[0-9]+$ ]] && [[ "$_bsel" -ge 1 ]] && [[ "$_bsel" -le "${#backups[@]}" ]]; then
                SELECTED_BACKUP="${backups[$((_bsel-1))]}"
                SELECTED_KNSV="$(find "$SELECTED_BACKUP" -maxdepth 1 -type f -name '*.knsv' | head -n 1)"

                _already_themed=0
                if backup_looks_themed "$SELECTED_BACKUP"; then
                    _already_themed=1
                fi
                if [[ "$_already_themed" -eq 1 ]]; then
                    echo
                    warn "The selected backup was taken from an already themed desktop."
                    echo "   Restoring this backup will NOT revert to a clean KDE desktop!"
                    echo "    Instead, it will restore a previous Caelestia state."
                    read -r -p "Are you sure you want to restore this backup? [y/N]: " _cwarn
                    if [[ "${_cwarn,,}" != "y" && "${_cwarn,,}" != "yes" ]]; then
                        echo "  Backup selection cancelled. Please select again."
                        continue
                    fi
                fi
                break
            else
                echo "Invalid selection."
            fi
        done
    fi
fi

if [[ -n "$SELECTED_BACKUP" ]] && [[ -f "$SELECTED_BACKUP/previous_lookandfeel.txt" ]]; then
    PREVIOUS_LOOKANDFEEL="$(cat "$SELECTED_BACKUP/previous_lookandfeel.txt")"
fi

# Undoing changes the installer made (the login shell, the Konsole profiles) happens
# whether or not the user chose to restore configs, and uses a pre-install snapshot if
# the selected backup is a snapshot of Caelestia itself.
UNDO_BACKUP="$SELECTED_BACKUP"
if [[ -z "$UNDO_BACKUP" ]] || backup_looks_themed "$UNDO_BACKUP"; then
    UNDO_BACKUP="$PREINSTALL_BACKUP"
fi
if [[ -n "$SELECTED_BACKUP" ]] && backup_looks_themed "$SELECTED_BACKUP"; then
    THEME_RESTORED_FROM_THEMED_BACKUP="true"
fi

ensure_konsave() {
    if command -v konsave >/dev/null 2>&1; then
        KONSAVE_BIN="$(command -v konsave)"
        return 0
    fi

    if ! command -v python3 >/dev/null 2>&1; then
        return 1
    fi

    info "Installing konsave for KDE profile restore..."
    KONSAVE_VENV_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/konsave-venv"
    if [[ ! -x "$KONSAVE_VENV_DIR/bin/konsave" ]]; then
        python3 -m venv "$KONSAVE_VENV_DIR" >/dev/null 2>&1 || return 1
        "$KONSAVE_VENV_DIR/bin/python" -m pip install --upgrade pip >/dev/null 2>&1 || true
        "$KONSAVE_VENV_DIR/bin/python" -m pip install --upgrade konsave >/dev/null 2>&1 || return 1
    fi

    KONSAVE_BIN="$KONSAVE_VENV_DIR/bin/konsave"
    [[ -x "$KONSAVE_BIN" ]]
}

# Same checksum the deploy step stamps each deployed config with, so a directory that
# still matches its stamp is Caelestia's own output and not the user's.
path_checksum() {
    local path="$1"
    if [[ ! -e "$path" ]]; then
        printf 'missing\n'
        return
    fi
    if [[ -d "$path" ]]; then
        (
            cd "$path" || exit 1
            find . -type f -print0 | sort -z | while IFS= read -r -d '' file; do
                sha256sum "$file"
            done
        ) | sha256sum | awk '{print $1}'
    else
        sha256sum "$path" | awk '{print $1}'
    fi
}

decoration_plugin_available() {
    local lib="${1#@}" root dir
    case "$lib" in
        "" | org.kde.breeze)
            return 0
            ;;
    esac
    for root in /usr/lib/qt6/plugins /usr/lib64/qt6/plugins /usr/local/lib/qt6/plugins \
        /usr/lib/x86_64-linux-gnu/qt6/plugins /usr/lib/aarch64-linux-gnu/qt6/plugins \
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
    if [[ -n "$source_dir" && -f "$source_dir/konsole.state" ]]; then
        state_file="$source_dir/konsole.state"
    elif [[ -f "$durable_state" ]]; then
        state_file="$durable_state"
    fi

    local pre_konsolerc pre_dir
    pre_konsolerc="$(konsole_state_value "$state_file" konsolerc)"
    pre_dir="$(konsole_state_value "$state_file" dir)"

    if [[ -n "$source_dir" && -f "$source_dir/.config/konsolerc" ]]; then
        if cp "$source_dir/.config/konsolerc" "$HOME/.config/konsolerc"; then
            ok "Restored konsolerc from backup"
        fi
    elif [[ -z "$pre_konsolerc" || "$pre_konsolerc" == "missing" ]]; then
        if [[ -f "$HOME/.config/konsolerc" ]] && grep -q '^DefaultProfile=Profile 1\.profile$' "$HOME/.config/konsolerc" 2>/dev/null; then
            rm -f "$HOME/.config/konsolerc"
            ok "Removed the installer-created ~/.config/konsolerc"
        fi
    fi

    if [[ -n "$source_dir" && -d "$source_dir/local/konsole" ]]; then
        rm -rf "$HOME/.local/share/konsole"
        if cp -r "$source_dir/local/konsole" "$HOME/.local/share/konsole"; then
            ok "Restored ~/.local/share/konsole from backup"
        else
            warn "Failed to restore ~/.local/share/konsole from backup"
        fi
    elif [[ -z "$pre_dir" || "$pre_dir" == "missing" ]] && [[ -n "$source_dir" || -f "$durable_state" ]]; then
        local profile="$HOME/.local/share/konsole/Profile 1.profile"
        if [[ -f "$profile" ]] && grep -q '^Name=Profile 1$' "$profile" 2>/dev/null; then
            rm -f "$profile"
            ok "Removed the installer-created Konsole profile"
        fi
        rmdir "$HOME/.local/share/konsole" 2>/dev/null || true
    fi
}

restore_or_remove() {
    local name="$1"
    local target="$2"
    local backup_subdir="$3"
    local backup_dir="$SELECTED_BACKUP"
    local backup_path=""

    if [[ -n "$backup_dir" ]] && [[ -e "$backup_dir/$backup_subdir/$name" ]]; then
        backup_path="$backup_dir/$backup_subdir/$name"
    fi

    if [[ -z "$backup_path" && -d "$target" ]]; then
        local stamp="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/deployed/$name.sha256"
        if [[ -f "$stamp" ]] && [[ "$(path_checksum "$target")" == "$(cat "$stamp" 2>/dev/null)" ]]; then
            rm -rf "$target"
            ok "Removed $name (unmodified since install)"
            return 0
        fi
        skip "No backup for $name - left in place (remove $target manually if you want it gone)"
        return 0
    fi

    rm -rf "$target"

    if [[ -n "$backup_path" ]]; then
        if cp -r "$backup_path" "$target"; then
            ok "Restored $name from backup"
        else
            warn "Failed to restore $name from backup - $target is now missing"
        fi
    else
        skip "No backup for $name - removed without restore"
    fi
}

section "Step 0 - Put the Plasma Desktop Back"

caelestia_restore_plasma_desktop() {
    local qdbus_bin="$1"

    kwriteconfig6 --file plasmashellrc --group Shell --key ShellPackage --delete 2>/dev/null || true

    if systemctl --user restart plasma-plasmashell.service >/dev/null 2>&1; then
        ok "Restarted plasmashell on the stock Plasma shell"
    elif pgrep -x plasmashell >/dev/null 2>&1; then
        plasmashell --replace >/dev/null 2>&1 &
        ok "Restarted plasmashell on the stock Plasma shell"
    else
        plasmashell >/dev/null 2>&1 &
        ok "Started plasmashell on the stock Plasma shell"
    fi

    if [[ -z "$qdbus_bin" ]]; then
        skip "No qdbus found - cannot check for a default panel"
        return 0
    fi

    local i
    for i in {1..20}; do
        "$qdbus_bin" org.kde.plasmashell /PlasmaShell evaluateScript "$(stock_panel_script)" 2>/dev/null && {
            ok "Confirmed the Plasma desktop has a panel"
            return 0
        }
        sleep 0.5
    done

    warn "Could not add a default panel. Add one via Edit Mode if the desktop is empty."
}

if command -v plasmashell >/dev/null 2>&1 &&
   { systemctl --user is-active --quiet plasma-plasmashell.service 2>/dev/null || pgrep -x plasmashell >/dev/null 2>&1; }; then
    caelestia_restore_plasma_desktop "$(command -v qdbus6 || command -v qdbus || true)"
else
    skip "plasmashell is not running - nothing to put back"
fi

section "Step 1 - Stop and Disable Services"

for svc in qs-kwin-bridge cliphist ydotoold kde-material-you-colors skwd-walld; do
    if systemctl --user is-enabled --quiet "${svc}.service" 2>/dev/null ||
       systemctl --user is-active  --quiet "${svc}.service" 2>/dev/null; then
        systemctl --user disable --now "${svc}.service" 2>/dev/null || true
        ok "Disabled user service: $svc"
    else
        skip "User service not active: $svc"
    fi
done

if systemctl --user is-enabled --quiet "caelestia-update-checker.timer" 2>/dev/null ||
   systemctl --user is-active  --quiet "caelestia-update-checker.timer" 2>/dev/null; then
    systemctl --user disable --now "caelestia-update-checker.timer" 2>/dev/null || true
    systemctl --user disable --now "caelestia-update-checker.service" 2>/dev/null || true
    ok "Disabled user timer: caelestia-update-checker"
fi

if systemctl is-enabled --quiet keyd 2>/dev/null ||
   systemctl is-active  --quiet keyd 2>/dev/null; then
    caelestia_sudo systemctl disable --now keyd 2>/dev/null || true
    ok "Disabled system service: keyd"
else
    skip "keyd not active"
fi

pkill -f "caelestia shell" 2>/dev/null || true
pkill -f "quickshell.*caelestia" 2>/dev/null || true
ok "Stopped any running shell processes"

section "Step 2 - Remove Service and Autostart Files"

USER_SYSTEMD="$HOME/.config/systemd/user"

for svc_file in \
    "$USER_SYSTEMD/qs-kwin-bridge.service" \
    "$USER_SYSTEMD/cliphist.service" \
    "$USER_SYSTEMD/ydotoold.service" \
    "$USER_SYSTEMD/kde-material-you-colors.service" \
    "$USER_SYSTEMD/caelestia-update-checker.service" \
    "$USER_SYSTEMD/caelestia-update-checker.timer" \
    "$USER_SYSTEMD/caelestia-shell-failed.service"
do
    if [[ -f "$svc_file" ]]; then
        rm -f "$svc_file"
        ok "Removed: $svc_file"
    fi
done

systemctl --user disable --now caelestia-shell.service >/dev/null 2>&1 || true
if [[ -f "$USER_SYSTEMD/caelestia-shell.service" ]]; then
    rm -f "$USER_SYSTEMD/caelestia-shell.service"
    ok "Removed: caelestia-shell.service"
fi
if [[ -d "$USER_SYSTEMD/caelestia-shell.service.d" ]]; then
    rm -rf "$USER_SYSTEMD/caelestia-shell.service.d"
    ok "Removed: caelestia-shell.service.d"
fi

for link in "$HOME"/.config/systemd/user/*.wants/caelestia-shell.service; do
    [[ -L "$link" ]] || continue
    [[ -e "$link" ]] && continue
    rm -f "$link"
    ok "Removed an enable link whose unit is gone: $link"
done

if [[ -f "$HOME/.config/autostart/caelestiashell.desktop" ]]; then
    systemctl --user disable app-caelestiashell@autostart.service >/dev/null 2>&1 || true
    rm -f "$HOME/.config/autostart/caelestiashell.desktop"
    ok "Removed the retired autostart entry: caelestiashell.desktop"
fi

systemctl --user daemon-reload 2>/dev/null || true

section "Step 3 - Remove Shell Installation"

if [[ -d "$HOME/.config/quickshell/caelestia" ]]; then
    rm -rf "$HOME/.config/quickshell/caelestia"
    ok "Removed ~/.config/quickshell/caelestia"
fi

if [[ -d "$HOME/.local/lib/caelestia" ]]; then
    rm -rf "$HOME/.local/lib/caelestia"
    ok "Removed ~/.local/lib/caelestia"
fi

for desktop_file in quickshell.desktop org.quickshell.desktop; do
    _df="$HOME/.local/share/applications/$desktop_file"
    if [[ -f "$_df" ]] && grep -qE '^[[:space:]]*X-KDE-Wayland-Interfaces=' "$_df"; then
        rm -f "$_df"
        ok "Removed ~/.local/share/applications/$desktop_file"
    fi
done

for qml_mod in Caelestia M3Shapes; do
    if [[ -d "$HOME/.local/lib/qt6/qml/$qml_mod" ]]; then
        rm -rf "$HOME/.local/lib/qt6/qml/$qml_mod"
        ok "Removed QML module: $qml_mod"
    fi
done

for icon_file in caelestia.svg org.quickshell.svg; do
    _icon="$HOME/.local/share/icons/hicolor/scalable/apps/$icon_file"
    if [[ -f "$_icon" ]]; then
        rm -f "$_icon"
        ok "Removed icon: $_icon"
    fi
done

if [[ -d "$HOME/.local/share/caelestia-shell" ]]; then
    rm -rf "$HOME/.local/share/caelestia-shell"
    ok "Removed legacy ~/.local/share/caelestia-shell"
fi

if [[ -d "$HOME/.local/share/caelestia" ]]; then
    rm -rf "$HOME/.local/share/caelestia"
    ok "Removed ~/.local/share/caelestia"
fi

shortcut_records() {
    awk '
        function string(obj, key,   re, rest) {
            re = "\"" key "\"[ \t]*:[ \t]*\""
            if (!match(obj, re))
                return ""
            rest = substr(obj, RSTART + RLENGTH)
            if (!match(rest, /^[^"]*/))
                return ""
            return substr(rest, 1, RLENGTH)
        }
        function keys(obj,   re, rest, out, key) {
            re = "\"keys\"[ \t]*:[ \t]*\\["
            if (!match(obj, re))
                return ""
            rest = substr(obj, RSTART + RLENGTH)
            out = ""
            while (match(rest, /"[^"]*"/)) {
                key = substr(rest, RSTART + 1, RLENGTH - 2)
                out = out (out == "" ? "" : sprintf("%c", 31)) key
                rest = substr(rest, RSTART + RLENGTH)
            }
            return out
        }
        { doc = doc $0 " " }
        END {
            while (match(doc, /\{[^{}]*\}/)) {
                start = RSTART
                len = RLENGTH
                obj = substr(doc, start, len)
                component = string(obj, "component")
                action = string(obj, "action")
                if (component != "" && action != "")
                    print component "\t" action "\t" string(obj, "componentFriendlyName") \
                        "\t" string(obj, "actionFriendlyName") "\t" keys(obj)
                doc = substr(doc, start + len)
            }
        }
    ' "$1"
}

shortcut_entry_tail() {
    awk '{
        for (i = 1; i <= length($0); i++) {
            c = substr($0, i, 1)
            if (c == "\\") { i++; continue }
            if (c == ",") { print substr($0, i + 1); exit }
        }
    }' <<< "$1"
}

restore_stolen_shortcuts() {
    local stolen="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/stolen-shortcuts.json"
    if [[ ! -f "$stolen" && -f "$HOME/.config/caelestia/stolen-shortcuts.json" ]]; then
        stolen="$HOME/.config/caelestia/stolen-shortcuts.json"
    fi
    [[ -f "$stolen" ]] || return 0

    local records
    records="$(shortcut_records "$stolen" 2>/dev/null || true)"
    [[ -n "$records" ]] || return 0

    if ! command -v kwriteconfig6 >/dev/null 2>&1; then
        warn "kwriteconfig6 is missing - the shortcuts the shell took over cannot be restored"
        return 0
    fi

    # The caller stops kglobalaccel before the backup restore so its in-memory state is
    # not flushed over the restored file; Step 11 starts it again.
    local component action component_friendly action_friendly recorded keys value existing tail label
    local restored=0
    local -a group
    while IFS=$'\t' read -r component action component_friendly action_friendly recorded; do
        [[ -n "$component" && -n "$action" ]] || continue

        keys="${recorded//$'\x1f'/$'\t'}"
        [[ -n "$keys" ]] || keys="none"

        group=(--group "$component")
        if [[ "$component" == *.desktop ]]; then
            group=(--group services --group "$component")
            value="$keys"
        else
            existing=""
            if command -v kreadconfig6 >/dev/null 2>&1; then
                existing="$(kreadconfig6 --file kglobalshortcutsrc "${group[@]}" --key "$action" 2>/dev/null || true)"
            fi
            value="${keys//\\/\\\\}"
            value="${value//,/\\,}"
            tail="$(shortcut_entry_tail "$existing")"
            if [[ -n "$tail" ]]; then
                value="$value,$tail"
            else
                label="${action_friendly:-$action}"
                label="${label//\\/\\\\}"
                value="$value,none,${label//,/\\,}"
                kwriteconfig6 --file kglobalshortcutsrc "${group[@]}" --key "_k_friendly_name" \
                    "${component_friendly:-$component}" 2>/dev/null || true
            fi
        fi

        if kwriteconfig6 --file kglobalshortcutsrc "${group[@]}" --key "$action" "$value" 2>/dev/null; then
            restored=$((restored + 1))
        fi
    done <<< "$records"

    if (( restored > 0 )); then
        ok "Restored $restored KDE shortcut(s) the shell had taken over"
    fi
}

section "Step 3b - Remove Shell State"

# stolen-shortcuts.json is kept until Step 6, after the backup restore, so the shortcuts
# the shell took over are re-applied on top of the restored configuration.
for stolen_dir in "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia" "$HOME/.config/caelestia"; do
    if [[ -f "$stolen_dir/stolen-screen-edges.json" ]]; then
        rm -f "$stolen_dir/stolen-screen-edges.json"
        ok "Removed stranded recovery file: ${stolen_dir/#$HOME/~}/stolen-screen-edges.json"
    fi
done

rm -f "$HOME/.config/caelestia/status_icons_order.txt"

for shell_cache in "$HOME/.cache/Caelestia" "$HOME/.cache/caelestia-shell"; do
    if [[ -d "$shell_cache" ]]; then
        rm -rf "$shell_cache"
        ok "Removed $shell_cache"
    fi
done

if [[ -d "$HOME/.config/Caelestia" ]]; then
    rm -rf "$HOME/.config/Caelestia"
    ok "Removed legacy ~/.config/Caelestia"
fi

if [[ -d "$HOME/.local/share/plasma/shells/caelestia.desktop" ]]; then
    rm -rf "$HOME/.local/share/plasma/shells/caelestia.desktop"
    ok "Removed ~/.local/share/plasma/shells/caelestia.desktop"
fi

if command -v kpackagetool6 >/dev/null 2>&1; then
    kpackagetool6 -t Plasma/Wallpaper -r net.dosowisko.PlasmaApplicationWallpaper >/dev/null 2>&1 || true
fi
if [[ -d "$HOME/.local/share/plasma/wallpapers/net.dosowisko.PlasmaApplicationWallpaper" ]]; then
    rm -rf "$HOME/.local/share/plasma/wallpapers/net.dosowisko.PlasmaApplicationWallpaper"
    ok "Removed Plasma wallpaper plugin: net.dosowisko.PlasmaApplicationWallpaper"
fi
rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/wallpaper-plugin-installed"

section "Step 4 - Remove Bridge Scripts"

for source_file in "$BUNDLE_DIR"/src/bin/*; do
    [[ -f "$source_file" ]] || continue
    bin_target="$HOME/.local/bin/$(basename -- "$source_file")"
    if [[ -f "$bin_target" ]]; then
        rm -f "$bin_target"
        ok "Removed: $bin_target"
    fi
done

for name in kcolorpicker qs-kwin-bridge.py caelestia-shortcuts caelestia-keyd-run ydotoold-wrapper caelestia-autostart.sh caelestia-cliphist; do
    bin_target="$HOME/.local/bin/$name"
    if [[ -f "$bin_target" ]]; then
        rm -f "$bin_target"
        ok "Removed: $bin_target"
    fi
done

if [[ -d "$HOME/.local/share/kwin/scripts/quickshell-kde-bridge" ]]; then
    rm -rf "$HOME/.local/share/kwin/scripts/quickshell-kde-bridge"
    ok "Removed KWin script: quickshell-kde-bridge"
fi

section "Step 5 - Restore or Remove Config Directories"

for cfg in btop fastfetch fish kitty micro thunar; do
    if [[ -e "$HOME/.config/$cfg" ]]; then
        restore_or_remove "$cfg" "$HOME/.config/$cfg" ".config"
    fi
done

if [[ -f "$HOME/.config/starship.toml" ]]; then
    restore_or_remove "starship.toml" "$HOME/.config/starship.toml" ".config"
fi

section "Step 6 - Revert KDE Settings"

kwriteconfig6 --file plasmarc         --group "OSD"              --key "Enabled"            "true"  2>/dev/null || true
kwriteconfig6 --file plasmarc         --group "OSD"              --key "ShowOnActiveScreen"  "true"  2>/dev/null || true
kwriteconfig6 --file kdeglobals       --group "KDE"              --key "OSDEnabled"          "true"  2>/dev/null || true
kwriteconfig6 --file plasmanotifyrc   --group "Notifications"    --key "LoudnessChangedOSD" "true"  2>/dev/null || true
kwriteconfig6 --file powerdevilrc     --group "BrightnessControl"--key "showOSD"            "true"  2>/dev/null || true
kwriteconfig6 --file powerdevilrc     --group "AC"               --key "brightnessosd"       "true"  2>/dev/null || true
kwriteconfig6 --file kmixrc           --group "Global"           --key "ShowOSD"            "true"  2>/dev/null || true
ok "Re-enabled KDE OSD notifications"

# Stop kglobalaccel before any kglobalshortcutsrc write below: on shutdown it flushes its
# in-memory (still stolen) shortcuts over the file otherwise. Step 11 restarts it.
systemctl --user stop plasma-kglobalaccel.service >/dev/null 2>&1 || true

if [[ -n "$SELECTED_KNSV" ]]; then
    if ensure_konsave; then
        info "Restoring KDE settings from konsave archive..."
        if "$KONSAVE_BIN" -i "$SELECTED_KNSV" >/dev/null 2>&1 && \
           "$KONSAVE_BIN" -a caelestia-preinstall >/dev/null 2>&1; then
            THEME_RESTORED_FROM_BACKUP="true"
            [[ -f "$SELECTED_BACKUP/.config/kwinrc" ]] && KWINRC_RESTORED="true"
            ok "Restored KDE settings from konsave backup."
        else
            warn "konsave restore failed, falling back to manual restore paths."
            SELECTED_KNSV=""
        fi
    else
        warn "konsave is unavailable, falling back to manual restore paths."
        SELECTED_KNSV=""
    fi
fi

if [[ -z "$SELECTED_KNSV" ]]; then
    MANUAL_KDE_RESTORE_COUNT=0
    if [[ -n "$SELECTED_BACKUP" ]]; then
        info "Restoring core KDE configuration files from backup..."
        for kde_cfg in \
            kdeglobals ksplashrc plasmarc kwinrc kwinrulesrc kcminputrc \
            plasma-org.kde.plasma.desktop-appletsrc; do
            if [[ -f "$SELECTED_BACKUP/.config/$kde_cfg" ]]; then
                if cp "$SELECTED_BACKUP/.config/$kde_cfg" "$HOME/.config/$kde_cfg"; then
                    ((MANUAL_KDE_RESTORE_COUNT++))
                    [[ "$kde_cfg" == "kwinrc" ]] && KWINRC_RESTORED="true"
                fi
            fi
        done
        if (( MANUAL_KDE_RESTORE_COUNT > 0 )); then
            THEME_RESTORED_FROM_BACKUP="true"
            ok "Restored $MANUAL_KDE_RESTORE_COUNT core KDE configuration file(s) from backup (including wallpaper and splash when present)."
        else
            warn "Selected backup did not contain expected core KDE config files. Falling back to Breeze defaults."
        fi
    fi

    if [[ "$THEME_RESTORED_FROM_BACKUP" != "true" ]]; then
        info "No theme backup found. Reverting to default Breeze theme..."
        kwriteconfig6 --file plasmarc --group "Theme" --key "name" "default"  2>/dev/null || true
        kwriteconfig6 --file kdeglobals --group "KDE"     --key "widgetStyle"  "Breeze" 2>/dev/null || true
        kwriteconfig6 --file kdeglobals --group "General" --key "ColorScheme"  "BreezeLight" 2>/dev/null || true
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "library" "org.kde.breeze" 2>/dev/null || true
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "theme"   "@breeze"        2>/dev/null || true
        kwriteconfig6 --file kcminputrc --group Mouse --key cursorTheme "breeze_cursors" 2>/dev/null || true
        ok "Reset KDE theme settings to Breeze."
    fi
fi

ensure_plasma_panel() {
    local qdbus_bin
    qdbus_bin="$(command -v qdbus6 || command -v qdbus || true)"
    if [[ -z "$qdbus_bin" ]]; then
        skip "No qdbus found - cannot check for a default panel"
        return 0
    fi
    pgrep -x plasmashell >/dev/null 2>&1 || return 0
    local i
    for i in {1..20}; do
        if "$qdbus_bin" org.kde.plasmashell /PlasmaShell evaluateScript "$(stock_panel_script)" 2>/dev/null; then
            ok "Confirmed the Plasma desktop has a panel"
            return 0
        fi
        sleep 0.5
    done
    warn "Could not add a default panel. Add one via Edit Mode if the desktop is empty."
}

# A konsave or config restore can replace plasma-org.kde.plasma.desktop-appletsrc after
# the panel Step 0 added, so check again once the restored settings are in place.
ensure_plasma_panel

kwriteconfig6 --file kwinrc --group "Plugins" --key "quickshell-kde-bridgeEnabled" "false" 2>/dev/null || true
kwriteconfig6 --file kwinrc --group "Plugins" --key "krohnkiteEnabled"             "false" 2>/dev/null || true
kwriteconfig6 --file kwinrc --group "Plugins" --key "kwin_workspace_trackerEnabled" "false" 2>/dev/null || true
ok "Disabled KWin plugins: quickshell-kde-bridge, krohnkite, kwin_workspace_tracker"

# Plasma 6.7+ rewrites rules from the flat `noborder`/`rules` format into per-rule groups
# indexed by `Order`, and renames some keys (noborder -> decorationpolicy). Delete every key
# present in our groups, not just the names we wrote, so migrated keys cannot linger with
# their match criteria stripped: a leftover decorationpolicy=none with no wmclass hides
# every window's title bar.
RULE_GROUPS_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/kwinrulesrc"
for rule_entry in "${CAELESTIA_RULE_KEYS[@]}"; do
    rule_group="${rule_entry%%|*}"
    {
        printf '%s\n' ${rule_entry#*|}
        if [[ -f "$RULE_GROUPS_FILE" ]]; then
            awk -v group="$rule_group" '
                /^\[/ { in_group = ($0 == "[" group "]"); next }
                in_group && /^[^#;[:space:]][^=]*=/ { sub(/[[:space:]]*=.*/, ""); print }
            ' "$RULE_GROUPS_FILE"
        fi
    } | sort -u | while IFS= read -r rule_key; do
        [[ -n "$rule_key" ]] || continue
        kwriteconfig6 --file kwinrulesrc --group "$rule_group" --key "$rule_key" --delete 2>/dev/null || true
    done
done

filter_rule_index() {
    local kept_rule
    while IFS= read -r kept_rule; do
        kept_rule="${kept_rule#"${kept_rule%%[![:space:]]*}"}"
        kept_rule="${kept_rule%"${kept_rule##*[![:space:]]}"}"
        [[ -n "$kept_rule" ]] || continue
        case " ${CAELESTIA_RULE_GROUPS[*]} " in
            *" $kept_rule "*) continue ;;
        esac
        printf '%s\n' "$kept_rule"
    done <<< "$(printf '%s' "$1" | tr ',' '\n')"
}

KEPT_RULE_COUNT=0
RULES_INDEX_READABLE=0
if command -v kreadconfig6 >/dev/null 2>&1; then
    RULES_INDEX_READABLE=1
    for index_key in rules Order; do
        index_value="$(kreadconfig6 --file kwinrulesrc --group General --key "$index_key" 2>/dev/null || true)"
        [[ -n "$index_value" ]] || continue
        kept_value="$(filter_rule_index "$index_value" | paste -sd, -)"
        if [[ -n "$kept_value" ]]; then
            kwriteconfig6 --file kwinrulesrc --group General --key "$index_key" "$kept_value" 2>/dev/null || true
            if [[ "$index_key" == "Order" || -z "$(kreadconfig6 --file kwinrulesrc --group General --key Order 2>/dev/null || true)" ]]; then
                KEPT_RULE_COUNT="$(printf '%s' "$kept_value" | tr ',' '\n' | grep -c . || true)"
            fi
        else
            kwriteconfig6 --file kwinrulesrc --group General --key "$index_key" --delete 2>/dev/null || true
        fi
    done
fi

if (( ! RULES_INDEX_READABLE )); then
    skip "kreadconfig6 is missing - the window rules list is left as it is"
elif (( KEPT_RULE_COUNT > 0 )); then
    kwriteconfig6 --file kwinrulesrc --group General --key count "$KEPT_RULE_COUNT" 2>/dev/null || true
else
    kwriteconfig6 --file kwinrulesrc --group General --key count --delete 2>/dev/null || true
fi
ok "Removed the Caelestia window rules from kwinrulesrc"

kwriteconfig6 --file plasmashellrc --group "Shell" --key "ShellPackage" --delete 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group "Greeter" --key "Theme" "org.kde.breeze.desktop" 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group Greeter --key WallpaperPlugin "org.kde.image" 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group net.dosowisko.PlasmaApplicationWallpaper --group General --key command --delete 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group net.dosowisko.PlasmaApplicationWallpaper --group General --key fps --delete 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key alwaysShowClock --delete 2>/dev/null || true
kwriteconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key showMediaControls --delete 2>/dev/null || true
ok "Restored stock KDE lock screen configuration."

_sync_wallpaper_script=""
for _candidate in \
    "$BUNDLE_DIR/shell/scripts/sync-kde-wallpaper-layout.sh" \
    "$HOME/.config/quickshell/caelestia/scripts/sync-kde-wallpaper-layout.sh"; do
    if [[ -f "$_candidate" ]]; then
        _sync_wallpaper_script="$_candidate"
        break
    fi
done

if [[ -n "$_sync_wallpaper_script" ]]; then
    if bash "$_sync_wallpaper_script" folder >/dev/null 2>&1; then
        ok "Switched KDE desktop layout to Folder View"
    else
        warn "Could not switch KDE desktop layout to Folder View"
    fi
fi

if [[ "$THEME_RESTORED_FROM_BACKUP" != "true" ]]; then
    kwriteconfig6 --file kwinrc --group "Desktops" --key "Number" "1" 2>/dev/null || true
    kwriteconfig6 --file kwinrc --group "Desktops" --key "Rows"   "1" 2>/dev/null || true
    for i in $(seq 1 5); do
        kwriteconfig6 --file kwinrc --group "Desktops" --key "Name_$i" "Desktop $i" 2>/dev/null || true
    done
    ok "Restored desktop count to 1"
fi

_bk_dir="$SELECTED_BACKUP"
_shortcut_source="$SELECTED_BACKUP"
if [[ -z "$_shortcut_source" ]] || backup_looks_themed "$_shortcut_source"; then
    _shortcut_source="$UNDO_BACKUP"
fi
if [[ -n "$_shortcut_source" ]] && [[ -f "$_shortcut_source/.config/kglobalshortcutsrc" ]]; then
    cp "$_shortcut_source/.config/kglobalshortcutsrc" "$HOME/.config/kglobalshortcutsrc"
    ok "Restored kglobalshortcutsrc from backup"
elif [[ -n "$_shortcut_source" ]]; then
    for i in $(seq 1 5); do
        kwriteconfig6 --file kglobalshortcutsrc --group "kwin" \
            --key "Switch to Desktop $i"  "none,none,Switch to Desktop $i"      2>/dev/null || true
        kwriteconfig6 --file kglobalshortcutsrc --group "kwin" \
            --key "Window to Desktop $i"  "none,none,Move Window to Desktop $i" 2>/dev/null || true
    done
    ok "Reset the installer's workspace shortcuts to KDE's defaults"
else
    skip "No backup was selected - leaving the workspace shortcuts alone"
fi

# Re-apply the shortcuts the shell took over on top of whatever was just restored:
# the backup may itself have been taken while Caelestia was running.
restore_stolen_shortcuts

for _stolen in "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/stolen-shortcuts.json" "$HOME/.config/caelestia/stolen-shortcuts.json"; do
    if [[ -f "$_stolen" ]]; then
        rm -f "$_stolen"
        ok "Removed stranded recovery file: ${_stolen/#$HOME/~}"
    fi
done

rm -f "$HOME/.local/share/konsole/MaterialYou.colorscheme"
rm -f "$HOME/.local/share/konsole/MaterialYouAlt.colorscheme"
rm -f "$HOME/.local/share/konsole/TempMyou.profile"
rm -f "$HOME/.local/share/konsole/rose-pine.colorscheme"
rm -f "$HOME/.local/share/konsole/rose-pine-dawn.colorscheme"
rm -f "$HOME/.local/share/color-schemes/MaterialYou"*.colors
rm -f "$HOME/.local/share/color-schemes/Matugen"*.colors
ok "Removed Konsole profiles generated by Caelestia"

_DARKLY_GTK_THEME="${XDG_DATA_HOME:-$HOME/.local/share}/themes/Darkly"
_GTK4_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-4.0"
if [[ -d "$_DARKLY_GTK_THEME" ]]; then
    info "Leaving $_DARKLY_GTK_THEME in place (delete manually if you want)."
fi
rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/desktoptheme/Darkly" 2>/dev/null || true
rm -f "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/desktoptheme/darkly" 2>/dev/null || true
if [[ -f "$_GTK4_DIR/gtk.css.created_by_darkly_installer.bak" ]]; then
    mv -f "$_GTK4_DIR/gtk.css.created_by_darkly_installer.bak" "$_GTK4_DIR/gtk.css"
fi
if [[ -f "$_GTK4_DIR/gtk-darkly.css" || -d "$_GTK4_DIR/darkly-gtk-assets" ]]; then
    rm -f "$_GTK4_DIR/gtk-darkly.css"
    rm -rf "$_GTK4_DIR/darkly-gtk-assets"
    ok "Removed Darkly GTK libadwaita files"
fi

restore_konsole "$UNDO_BACKUP"

section "Step 7 - Revert Shell Changes"

restore_shell_rc() {
    local key="$1"
    local target="$2"
    local state_file="$SELECTED_BACKUP/shellrc/$key.state"
    local backup_file="$SELECTED_BACKUP/shellrc/$key"

    if [[ ! -f "$state_file" ]]; then
        return 1
    fi

    local state
    state="$(cat "$state_file" 2>/dev/null || true)"
    case "$state" in
        present)
            mkdir -p "$(dirname "$target")"
            if [[ -f "$backup_file" ]]; then
                cp "$backup_file" "$target"
                ok "Restored $target from backup"
                return 0
            fi
            ;;
        missing)
            if [[ -f "$target" ]] && [[ ! -s "$target" ]]; then
                rm -f "$target"
                ok "Removed $target (it did not exist before install)"
                return 0
            fi
            if [[ -e "$target" ]]; then
                info "Left $target in place: it did not exist at install time, but it is not empty now."
            fi
            ;;
    esac

    return 1
}

if [[ -n "$SELECTED_BACKUP" ]]; then
    if restore_shell_rc "bashrc" "$HOME/.bashrc"; then
        SHELL_RC_RESTORED="true"
    fi
    if restore_shell_rc "zshrc" "$HOME/.zshrc"; then
        SHELL_RC_RESTORED="true"
    fi
    if restore_shell_rc "fish_config" "$HOME/.config/fish/config.fish"; then
        SHELL_RC_RESTORED="true"
    fi
fi

_durable_shell_record="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/previous_shell.txt"
_PREV_SHELL=""
if [[ -n "$UNDO_BACKUP" ]] && [[ -f "$UNDO_BACKUP/previous_shell.txt" ]]; then
    _PREV_SHELL="$(cat "$UNDO_BACKUP/previous_shell.txt" 2>/dev/null || true)"
fi
if [[ -z "$_PREV_SHELL" ]] && [[ -f "$_durable_shell_record" ]]; then
    _PREV_SHELL="$(cat "$_durable_shell_record" 2>/dev/null || true)"
fi

_RESTORE_SHELL=""
if [[ -n "$_PREV_SHELL" ]]; then
    if grep -x -q -- "$_PREV_SHELL" /etc/shells 2>/dev/null; then
        _RESTORE_SHELL="$_PREV_SHELL"
    else
        warn "Previous shell ($_PREV_SHELL) is not listed in /etc/shells. Falling back to bash."
        if command -v bash >/dev/null 2>&1; then
            _RESTORE_SHELL="$(command -v bash)"
        else
            _RESTORE_SHELL="/bin/bash"
        fi
    fi
fi

current_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
if [[ -n "$_RESTORE_SHELL" ]]; then
    if [[ "$current_shell" == "$_RESTORE_SHELL" ]]; then
        info "Login shell is already $_RESTORE_SHELL."
    elif caelestia_sudo chsh -s "$_RESTORE_SHELL" "$(id -un)" 2>/dev/null; then
        ok "Login shell reverted to $_RESTORE_SHELL"
    else
        warn "Could not change login shell to $_RESTORE_SHELL. Run: chsh -s $_RESTORE_SHELL"
    fi
elif [[ -n "$current_shell" ]]; then
    info "No previous login shell was recorded, so the login shell ($current_shell) is left as it is."
fi
rm -f "$_durable_shell_record" "${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/konsole.state"

if [[ "$SHELL_RC_RESTORED" == "true" ]]; then
    info "Skipped shell rc line cleanup because original rc files were restored exactly from backup."
else
    strip_caelestia_env() {
        local rc="$1"
        shift
        local -a patterns=()
        local prefix
        for prefix in "$@"; do
            patterns+=(-e "/^[[:space:]]*${prefix}[[:space:]]+QML2_IMPORT_PATH.*caelestia/d")
            patterns+=(-e "/^[[:space:]]*${prefix}[[:space:]]+CAELESTIA_LIB_DIR.*caelestia/d")
        done
        sed -i -E "${patterns[@]}" "$rc" 2>/dev/null || true
    }

    for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$HOME/.config/fish/config.fish"; do
        [[ -f "$rc" ]] || continue

        case "$rc" in
            */config.fish) strip_caelestia_env "$rc" "set -gx" "set -x" ;;
            *)             strip_caelestia_env "$rc" "export" ;;
        esac

        ok "Removed Caelestia env vars from $rc"
    done
fi

if [[ -f "$HOME/.config/environment.d/caelestia.conf" ]]; then
    rm -f "$HOME/.config/environment.d/caelestia.conf"
    ok "Removed the Caelestia environment file"
fi

if [[ -f "$HOME/.config/plasma-workspace/env/caelestia.sh" ]]; then
    rm -f "$HOME/.config/plasma-workspace/env/caelestia.sh"
    ok "Removed the Caelestia Plasma session environment script"
fi

PATH_SH="$HOME/.config/plasma-workspace/env/path.sh"
PLUGIN_PATH_LINE='export QML_IMPORT_PATH="$HOME/.local/lib64/qml:$HOME/.local/lib/qml:$QML_IMPORT_PATH"'
if [[ -f "$PATH_SH" ]] && grep -qxF "$PLUGIN_PATH_LINE" "$PATH_SH"; then
    grep -vxF "$PLUGIN_PATH_LINE" "$PATH_SH" > "$PATH_SH.caelestia.$$" 2>/dev/null &&
        mv -f "$PATH_SH.caelestia.$$" "$PATH_SH"
    rm -f "$PATH_SH.caelestia.$$"
    if [[ -s "$PATH_SH" ]]; then
        ok "Removed the Caelestia QML import path from $PATH_SH"
    else
        rm -f "$PATH_SH"
        ok "Removed $PATH_SH (it only held the Caelestia import path)"
    fi
fi
rmdir "$HOME/.config/plasma-workspace/env" 2>/dev/null || true

section "Step 8 - Remove System-level Files"

if [[ -f /etc/keyd/quickshell.conf ]]; then
    caelestia_sudo rm -f /etc/keyd/quickshell.conf
    ok "Removed /etc/keyd/quickshell.conf"
    caelestia_sudo rmdir /etc/keyd 2>/dev/null || true
fi

UINPUT_RULE_LINE='KERNEL=="uinput", MODE="0600", OPTIONS+="static_node=uinput", TAG+="uaccess"'
for uinput_rule in /etc/udev/rules.d/70-uinput.rules /etc/udev/rules.d/80-uinput.rules; do
    [[ -f "$uinput_rule" ]] || continue
    if caelestia_sudo grep -qxF "$UINPUT_RULE_LINE" "$uinput_rule" 2>/dev/null; then
        caelestia_sudo rm -f "$uinput_rule"
        caelestia_sudo udevadm control --reload-rules 2>/dev/null || true
        ok "Removed udev rule: $(basename "$uinput_rule")"
    else
        skip "Left $(basename "$uinput_rule") alone: it is not the rule the installer writes"
    fi
done

CCACHE_FLAG="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/ccache-enabled"
if [[ -f "$CCACHE_FLAG" ]] && [[ -f /etc/makepkg.conf ]]; then
    if caelestia_sudo sed -i 's/\(^\|[[:space:]]\)ccache\([[:space:]]\|$\)/\1!ccache\2/' /etc/makepkg.conf; then
        rm -f "$CCACHE_FLAG"
        ok "Reverted ccache in /etc/makepkg.conf"
    else
        warn "Could not revert ccache in /etc/makepkg.conf; retaining ownership marker."
    fi
fi

if [[ -f /etc/sudoers.d/ydotoold-nopasswd ]]; then
    caelestia_sudo rm -f /etc/sudoers.d/ydotoold-nopasswd
    ok "Removed sudoers rule: ydotoold-nopasswd"
fi

if [[ -f /etc/sudoers.d/caelestia-sddm-sync ]]; then
    caelestia_sudo rm -f /etc/sudoers.d/caelestia-sddm-sync
    ok "Removed sudoers rule: caelestia-sddm-sync"
fi

if [[ -d /usr/share/sddm/themes/caelestia ]]; then
    caelestia_sudo rm -rf /usr/share/sddm/themes/caelestia
    ok "Removed SDDM theme: /usr/share/sddm/themes/caelestia"
fi
for dropin in /etc/sddm.conf.d/caelestia.conf /etc/sddm.conf.d/zz-caelestia.conf; do
    if [[ -f "$dropin" ]]; then
        caelestia_sudo rm -f "$dropin"
        ok "Removed SDDM config drop-in: $(basename "$dropin")"
    fi
done
SDDM_CONF_BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/sddm.conf.theme-current"
if command -v kwriteconfig6 >/dev/null 2>&1; then
    if [[ -f "$SDDM_CONF_BACKUP" ]]; then
        PREVIOUS_CURRENT="$(cat "$SDDM_CONF_BACKUP")"
        if [[ "$PREVIOUS_CURRENT" == "#none" ]]; then
            caelestia_sudo kwriteconfig6 --file /etc/sddm.conf --group Theme --key Current --delete 2>/dev/null || true
            ok "Removed the login screen theme selection from /etc/sddm.conf"
        else
            caelestia_sudo kwriteconfig6 --file /etc/sddm.conf --group Theme --key Current "$PREVIOUS_CURRENT" 2>/dev/null || true
            ok "Restored the login screen theme in /etc/sddm.conf (${PREVIOUS_CURRENT})"
        fi
        rm -f "$SDDM_CONF_BACKUP"
    elif [[ "$(kreadconfig6 --file /etc/sddm.conf --group Theme --key Current 2>/dev/null || true)" == "caelestia" ]]; then
        caelestia_sudo kwriteconfig6 --file /etc/sddm.conf --group Theme --key Current --delete 2>/dev/null || true
        ok "Removed the login screen theme selection from /etc/sddm.conf"
    fi
fi

if [[ -f /usr/local/bin/caelestia-greeter-sync ]]; then
    caelestia_sudo rm -f /usr/local/bin/caelestia-greeter-sync
    ok "Removed login screen sync helper: caelestia-greeter-sync"
fi

BREEZE_THEME_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/breeze-theme.conf.orig"
if regular_file "$BREEZE_THEME_STATE" && [[ -s "$BREEZE_THEME_STATE" ]]; then
    if [[ -f /usr/share/sddm/themes/breeze/theme.conf ]] &&
       privileged_copy_file "$BREEZE_THEME_STATE" /usr/share/sddm/themes/breeze/theme.conf 0644 2>/dev/null; then
        rm -f "$BREEZE_THEME_STATE"
        ok "Restored the stock Breeze login screen configuration"
    else
        warn "Could not restore /usr/share/sddm/themes/breeze/theme.conf (saved copy: $BREEZE_THEME_STATE)"
    fi
fi

if [[ -f /etc/pam.d/kde-face ]] &&
    caelestia_sudo grep -Fqx '# Managed by Caelestia face authentication setup.' /etc/pam.d/kde-face 2>/dev/null; then
    caelestia_sudo rm -f /etc/pam.d/kde-face
    ok "Removed Caelestia face authentication PAM service"
fi

if [[ -d /usr/lib/caelestia ]]; then
    caelestia_sudo rm -rf /usr/lib/caelestia
    ok "Removed privileged helper directory: /usr/lib/caelestia"
fi

if [[ -f /etc/yum.repos.d/home:luisbocanegra.repo ]]; then
    caelestia_sudo rm -f "/etc/yum.repos.d/home:luisbocanegra.repo"
    ok "Removed the audio visualiser's OBS repository: home:luisbocanegra.repo"
fi
if [[ -f /etc/plasmalogin.conf ]] && command -v kwriteconfig6 >/dev/null 2>&1; then
    caelestia_sudo kwriteconfig6 --file /etc/plasmalogin.conf --group Greeter --group Wallpaper --group org.kde.image --group General --key Image --delete 2>/dev/null || true
    ok "Removed the login screen wallpaper from /etc/plasmalogin.conf"
fi
PLASMALOGIN_HOME="$(getent passwd plasmalogin | cut -d: -f6)"
if [[ -n "$PLASMALOGIN_HOME" && "$PLASMALOGIN_HOME" != "/" ]]; then
    if [[ -d "$PLASMALOGIN_HOME/wallpapers/caelestia" ]]; then
        caelestia_sudo rm -rf "$PLASMALOGIN_HOME/wallpapers/caelestia"
        ok "Removed the login screen's copy of the wallpaper"
    fi
    for file in kdeglobals plasmarc kxkbrc kcminputrc plasma-localerc; do
        [[ -f "$PLASMALOGIN_HOME/.config/$file" ]] && caelestia_sudo rm -f "$PLASMALOGIN_HOME/.config/$file"
    done
    if [[ -d "$PLASMALOGIN_HOME/.local/share/color-schemes" ]]; then
        caelestia_sudo rm -f "$PLASMALOGIN_HOME/.local/share/color-schemes/Matugen"*.colors
        ok "Removed the login screen's copies of the colour schemes"
    fi
fi

CLI_JSON="$HOME/.config/caelestia/cli.json"
if [[ -f "$CLI_JSON" ]] && command -v python3 &>/dev/null; then
    if python3 - "$CLI_JSON" <<'PYEOF'
import json, sys, os, re
cli_path = sys.argv[1]
if not os.path.exists(cli_path):
    sys.exit(0)
with open(cli_path) as f:
    config = json.load(f)
if not isinstance(config, dict):
    print(f"{cli_path} does not hold a JSON object", file=sys.stderr)
    sys.exit(3)
changed = False
ours = re.compile(
    r'\s*&&\s*sudo\s+(?:-\S+\s+)*\S*(?:sync\.sh|caelestia-greeter-sync)\s+--posthook'
    r'|sudo\s+(?:-\S+\s+)*\S*(?:sync\.sh|caelestia-greeter-sync)\s+--posthook\s*&&\s*'
    r'|sudo\s+(?:-\S+\s+)*\S*(?:sync\.sh|caelestia-greeter-sync)\s+--posthook'
)
for section in ("wallpaper", "theme"):
    block = config.get(section)
    if not isinstance(block, dict):
        continue
    hook = block.get("postHook", "")
    if not hook:
        continue
    cleaned = ours.sub('', hook).strip()
    if cleaned != hook:
        changed = True
        if cleaned:
            block["postHook"] = cleaned
        else:
            del block["postHook"]
if changed:
    with open(cli_path, "w") as f:
        json.dump(config, f, indent=4)
PYEOF
    then
        ok "Removed SDDM posthooks from cli.json"
    else
        warn "Could not edit $CLI_JSON; remove the Caelestia postHooks from it by hand."
    fi
fi

rm -f "$HOME/.config/caelestia/templates/sddm-theme.conf"

for link in /usr/local/bin/sass /usr/local/bin/qdbus6 /usr/local/bin/caelestia /usr/local/bin/wl-clip-persist /usr/local/bin/gpu-screen-recorder; do
    if [[ -L "$link" ]]; then
        caelestia_sudo rm -f "$link"
        ok "Removed: $link"
    fi
done

for effect_lib in /usr/lib/qt6/plugins/kwin/effects/plugins/kwin_workspace_tracker.so /usr/lib64/qt6/plugins/kwin/effects/plugins/kwin_workspace_tracker.so; do
    if [[ -f "$effect_lib" ]]; then
        caelestia_sudo rm -f "$effect_lib"
        ok "Removed system KWin effect: $effect_lib"
    fi
done

if groups "$(id -un)" | grep -q '\binput\b'; then
    caelestia_sudo gpasswd -d "$(id -un)" input 2>/dev/null || \
        warn "Could not remove the user from input group. Run: sudo gpasswd -d $(id -un) input"
    ok "Removed $(id -un) from 'input' group (takes effect on next login)"
fi

if [[ "$REMOVE_PACKAGES" == "true" ]]; then
    section "Step 9 - Remove Packages (Optional)"

    ARCH_PACKAGES=(
        quickshell matugen
        skwd-wall-v2-bin skwd-lens-bin skwd-drawing-model skwd-paper-plasma
        plasma6-applets-audio-visualizer
        konsole zsh fish eza fastfetch starship btop
        swappy gpu-screen-recorder power-profiles-daemon
        wl-clipboard cliphist wl-clip-persist app2unit libcava
        tesseract tesseract-data-eng
        lazygit jq
        imagemagick sassc xdg-utils xdg-user-dirs spectacle
        print-manager plasma-keyboard
        adw-gtk-theme papirus-icon-theme darkly darkly-bin
        ttf-jetbrains-mono-nerd ttf-material-symbols-variable
        ttf-rubik-vf ttf-cascadia-code-nerd
        noto-fonts noto-fonts-cjk noto-fonts-emoji
    )

    FEDORA_PACKAGES=(
        quickshell-git matugen
        konsole zsh fish eza fastfetch starship btop
        swappy gpu-screen-recorder gpu-screen-recorder-ui power-profiles-daemon
        wl-clipboard cliphist wl-clip-persist app2unit libcava libcava-devel
        tesseract tesseract-langpack-eng
        jq
        ImageMagick sassc xdg-utils xdg-user-dirs spectacle
        plasma-print-manager plasma-keyboard
        adw-gtk3-theme papirus-icon-theme darkly
        google-rubik-fonts google-noto-sans-fonts
        google-noto-sans-cjk-ttc-fonts google-noto-emoji-fonts
    )

    DEBIAN_PACKAGES=(
        quickshell matugen
        konsole zsh fish eza fastfetch starship btop
        swappy gpu-screen-recorder power-profiles-daemon
        wl-clipboard cliphist wl-clip-persist app2unit cava libcava
        tesseract-ocr tesseract-ocr-eng
        jq yq
        imagemagick sassc xdg-utils kde-spectacle
        print-manager plasma-keyboard
        adw-gtk3 adw-gtk3-theme papirus-icon-theme darkly
    )

    case "$BASE_DISTRO" in
        arch)
            _pkg_list=("${ARCH_PACKAGES[@]}")
            _remove_cmd=(yay -Rns --noconfirm)
            ;;
        fedora)
            _pkg_list=("${FEDORA_PACKAGES[@]}")
            _remove_cmd=(caelestia_sudo dnf remove -y)
            ;;
        debian)
            _pkg_list=("${DEBIAN_PACKAGES[@]}")
            _remove_cmd=(caelestia_sudo apt-get remove -y)
            ;;
        *)
            _pkg_list=()
            _remove_cmd=()
            ;;
    esac

    if [[ ${#_pkg_list[@]} -gt 0 ]]; then
        mapfile -t _installed < <(filter_installed "${_pkg_list[@]}")
        if [[ ${#_installed[@]} -eq 0 ]]; then
            skip "None of the listed packages are installed"
        else
            warn "Packages installed by caelestia that are also common desktop tools:"
            for _i in "${!_installed[@]}"; do
                printf '  %2d) %s\n' "$((_i + 1))" "${_installed[_i]}"
            done
            echo "  Enter the numbers to remove (e.g. 1 3 5-9), 'all' for every package,"
            echo "  or press Enter to keep them all."

            _selected=()
            read -r -p "Selection [keep all]: " _pkg_choice || _pkg_choice=""
            case "${_pkg_choice,,}" in
                all|a)
                    _selected=("${_installed[@]}")
                ;;
                *)
                    mapfile -t _idx < <(select_indices "${#_installed[@]}" "$_pkg_choice")
                    for _n in "${_idx[@]}"; do
                        _selected+=("${_installed[_n]}")
                    done
                ;;
            esac

            if [[ ${#_selected[@]} -gt 0 ]]; then
                "${_remove_cmd[@]}" "${_selected[@]}" 2>/dev/null || \
                    warn "Some packages could not be removed automatically. Check manually."
                ok "Removed ${#_selected[@]} package(s)"
            else
                skip "Package removal skipped"
            fi
        fi
    fi

    if command -v caelestia >/dev/null 2>&1 || python3 -m caelestia --help &>/dev/null 2>&1; then
        caelestia_sudo pip3 uninstall -y caelestia 2>/dev/null || true
        pip3 uninstall -y caelestia 2>/dev/null || true
        ok "Removed caelestia pip package"
    fi

    if command -v uv >/dev/null 2>&1; then
        uv tool uninstall kde-material-you-colors 2>/dev/null || true
        ok "Removed uv tools: kde-material-you-colors"
    fi

    if command -v kpackagetool6 >/dev/null 2>&1; then
        if kpackagetool6 -t KWin/Script -s krohnkite >/dev/null 2>&1; then
            kpackagetool6 -t KWin/Script -r krohnkite 2>/dev/null || true
            ok "Removed Krohnkite KWin script"
        fi
    fi
else
    skip "Package removal skipped (user chose to keep packages)"
fi

section "Step 10 - Clean Up Cache and Build Artifacts"

for build_dir in "$BUNDLE_DIR/shell/build" "$BUNDLE_DIR/shell/plugin/build"; do
    if [[ -d "$build_dir" ]]; then
        rm -rf "$build_dir"
        ok "Removed build dir: $build_dir"
    fi
done

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde"
if [[ -d "$CACHE_DIR" ]]; then
    read -r -p "Remove installer cache at $CACHE_DIR? [y/N]: " _cache_confirm
    if [[ "${_cache_confirm,,}" == "y" || "${_cache_confirm,,}" == "yes" ]]; then
        rm -rf "$CACHE_DIR"
        ok "Removed installer cache"
    else
        skip "Kept installer cache at $CACHE_DIR"
    fi
fi

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
if [[ -d "$STATE_DIR" ]]; then
    rm -rf "$STATE_DIR"
    ok "Removed $STATE_DIR"
fi

_UPD_DIR="${HOME:?}/.config/caelestia-update"
if [[ -d "$_UPD_DIR" ]]; then
    rm -rf "${_UPD_DIR:?}/repo" "${_UPD_DIR:?}/bin"
    for _upd_entry in "$_UPD_DIR"/*; do
        [[ -e "$_upd_entry" ]] || continue
        if [[ "$(basename -- "$_upd_entry")" == "backups" ]]; then
            continue
        fi
        rm -rf "$_upd_entry"
    done
    rmdir "$_UPD_DIR" 2>/dev/null || true
    ok "Removed the updater's clone from ~/.config/caelestia-update"
fi

section "Step 11 - Reload KDE"

_kdeco_library="$(kreadconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "library" 2>/dev/null || true)"
_deco_needs_reset=false
if [[ -n "$_kdeco_library" ]] && ! decoration_plugin_available "$_kdeco_library"; then
    _deco_needs_reset=true
fi
if [[ "$_kdeco_library" == "org.kde.darkly" ]] && {
    [[ "$KWINRC_RESTORED" != "true" ]] || [[ "$THEME_RESTORED_FROM_THEMED_BACKUP" == "true" ]]
}; then
    _deco_needs_reset=true
fi
if [[ "$_deco_needs_reset" == "true" ]]; then
    warn "The configured window decoration (${_kdeco_library:-unset}) is not usable after the uninstall; resetting it to Breeze."
    kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "library" "org.kde.breeze" 2>/dev/null || true
    kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "theme" "Breeze" 2>/dev/null || true
    kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" --key "NoPlugin" "false" 2>/dev/null || true
fi

qdbus6 org.kde.KWin /KWin reconfigure                    2>/dev/null || true
systemctl --user restart plasma-kglobalaccel.service      2>/dev/null || true
kbuildsycoca6 --noincremental                             2>/dev/null || true

if command -v lookandfeeltool >/dev/null 2>&1; then
    if [[ -n "$PREVIOUS_LOOKANDFEEL" ]]; then
        info "Reapplying previous KDE look-and-feel: $PREVIOUS_LOOKANDFEEL"
        lookandfeeltool --apply "$PREVIOUS_LOOKANDFEEL" 2>/dev/null || \
            warn "Could not apply $PREVIOUS_LOOKANDFEEL with lookandfeeltool."
    elif [[ "$THEME_RESTORED_FROM_BACKUP" == "true" ]]; then
        info "Skipping Breeze look-and-feel apply because theme was restored from backup."
    else
        lookandfeeltool --apply "org.kde.breeze.desktop" 2>/dev/null || true
    fi
fi

if command -v plasmashell >/dev/null 2>&1; then
    if ! systemctl --user is-active --quiet plasma-plasmashell.service 2>/dev/null &&
       ! pgrep -x plasmashell >/dev/null 2>&1; then
        systemctl --user restart plasma-plasmashell.service >/dev/null 2>&1 ||
            { plasmashell >/dev/null 2>&1 & }
        ok "Restarted plasmashell"
    fi
fi
ensure_plasma_panel

ok "KDE reloaded"

section "Uninstall Complete"
echo
ok "Caelestia has been uninstalled."
echo
echo "  Backups of your original configs are in:  $BUNDLE_DIR/backups/"
echo
warn "Please log out and back in to fully apply all changes."
echo

read -r -p "Would you like to log out now? (y/N): " response
case "$response" in
    [yY][eE][sS]|[yY])
        echo "Logging out..."
        qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout 2>/dev/null
        ;;
    *)
        echo "Exiting script. Please remember to log out manually later."
        ;;
esac
