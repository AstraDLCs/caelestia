#!/usr/bin/env bash

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/privileges.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/virtual-desktops.sh"

echo
echo ""
echo "  Caelestia  Live System Tweaks"
echo ""

# This script runs again on every update, so anything it would only ever override stays
# with the install: turning the OSD or the splash back on, or re-adding panels someone
# removed, is a choice an update must not quietly undo.
fresh_install_only() {
    if [[ "${CAELESTIA_FRESH_INSTALL:-0}" == "1" ]]; then
        return 0
    fi
    skip "Not an install - leaving $1 alone."
    return 1
}

tweak_disable_kde_osd() {
    if [[ "${CAELESTIA_FRESH_INSTALL:-0}" != "1" ]]; then
        local current
        current="$(kreadconfig6 --file plasmarc --group "OSD" --key "Enabled" 2>/dev/null || true)"
        if [[ -n "$current" ]]; then
            skip "KDE OSD setting already configured - leaving it alone."
            return 0
        fi
    fi
    info "Disabling KDE OSD popups (volume/brightness)..."

    kwriteconfig6 --file plasmarc --group "OSD" --key "Enabled" "false" 2>/dev/null || true
    kwriteconfig6 --file plasmarc --group "OSD" --key "ShowOnActiveScreen" "false" 2>/dev/null || true

    kwriteconfig6 --file kdeglobals --group "KDE" --key "OSDEnabled" "false" 2>/dev/null || true

    kwriteconfig6 --file plasmanotifyrc --group "Notifications" \
        --key "LoudnessChangedOSD" "false" 2>/dev/null || true

    kwriteconfig6 --file powerdevilrc --group "BrightnessControl" \
        --key "showOSD" "false" 2>/dev/null || true
    kwriteconfig6 --file powerdevilrc --group "AC" \
        --key "brightnessosd" "false" 2>/dev/null || true

    kwriteconfig6 --file kmixrc --group "Global" --key "ShowOSD" "false" 2>/dev/null || true

    ok "KDE OSD popups disabled."
}

first_install() {
    local existing
    existing="$(kreadconfig6 --file kwinrc --group "Desktops" --key "Number" 2>/dev/null || true)"
    [[ -z "$existing" ]]
}

tweak_five_desktops() {
    ensure_five_virtual_desktops
}

tweak_remove_panels() {
    fresh_install_only "the Plasma panels" || return 0
    if ! first_install; then
        skip "Not a first install - leaving Plasma panels alone."
        return 0
    fi
    info "Removing KDE Plasma panels..."

    if qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
        "var p = panels(); for (var i = 0; i < p.length; i++) { p[i].remove(); }" \
        2>/dev/null; then
        ok "KDE panels removed."
        return 0
    fi

    python3 - <<'EOF' || warn "Failed to remove KDE panels from config."
import os
import re

path = os.path.expanduser("~/.config/plasma-org.kde.plasma.desktop-appletsrc")
if not os.path.exists(path):
    raise SystemExit(0)

lines = open(path, "r", encoding="utf-8").read().splitlines()

panel_ids = set()
current = None
for line in lines:
    s = line.strip()
    m = re.match(r"^\[Containments\]\[(\d+)\]$", s)
    if m:
        current = m.group(1)
    elif s.startswith("[Containments][") and not re.match(r"^\[Containments\]\[\d+\]$", s):
        continue
    elif s.startswith("[") and s.endswith("]"):
        current = None
    elif current is not None and re.match(r"^(formfactor\s*=\s*[23]|plugin\s*=\s*org\.kde\.plasma\.panel)\s*$", s, re.IGNORECASE):
        panel_ids.add(current)

if not panel_ids:
    raise SystemExit(0)

out = []
skip = False
for line in lines:
    s = line.strip()
    m = re.match(r"^\[Containments\]\[(\d+)\]$", s)
    if m:
        skip = m.group(1) in panel_ids
        if skip:
            continue
    elif s.startswith("[Containments][") and not m:
        pass
    elif s.startswith("[") and s.endswith("]"):
        skip = False
    if skip:
        continue
    out.append(line)

with open(path, "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
print(f"Removed {len(panel_ids)} KDE panel(s)")
EOF

    ok "KDE panels removed."
}

tweak_no_splash_screen() {
    fresh_install_only "the Plasma splash screen" || return 0
    info "Turning off the Plasma startup splash..."

    kwriteconfig6 --file ksplashrc --group KSplash --key Engine "none" 2>/dev/null || true

    ok "Plasma splash screen disabled."
}

tweak_reload_kde() {
    info "Reloading KWin and plasma-kglobalaccel..."
    qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
    systemctl --user restart plasma-kglobalaccel.service 2>/dev/null || true
    ok "KDE daemons reloaded."
}

tweak_default_scheme() {
    info "Setting default Caelestia color scheme..."
    if command -v caelestia >/dev/null 2>&1; then
        STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
        CURRENT=""
        if [[ -s "$STATE_DIR/scheme.json" ]] && command -v python3 >/dev/null 2>&1; then
            CURRENT="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("name", ""))' "$STATE_DIR/scheme.json" 2>/dev/null || true)"
        fi
        if [[ -n "$CURRENT" && "$CURRENT" != "dynamic" ]]; then
            info "Keeping user-selected Caelestia color scheme ($CURRENT)."
            ok "Default Caelestia color scheme kept."
            return
        fi

        # The color command leaves the shell's smartScheme setting for its caller to state. Without
        # it, an update on a bright wallpaper turns a dark desktop light.
        local -a smart_arg=()
        local shell_config="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/shell.json"
        if [[ -s "$shell_config" ]] && command -v python3 >/dev/null 2>&1 \
            && python3 -c 'import json,sys; sys.exit(json.load(open(sys.argv[1])).get("services", {}).get("smartScheme") is not False)' "$shell_config" 2>/dev/null; then
            smart_arg=(--no-smart)
        fi

        WALLPAPER="$(cat "$STATE_DIR/wallpaper/path.txt" 2>/dev/null || true)"
        if [[ -n "$WALLPAPER" && -f "$WALLPAPER" ]]; then
            timeout 10s caelestia wallpaper -f "$WALLPAPER" "${smart_arg[@]}" >/dev/null 2>&1 || true
        fi
        timeout 10s caelestia scheme set -n dynamic "${smart_arg[@]}" >/dev/null 2>&1 || true
    fi
    ok "Default Caelestia color scheme set."
}


login_shell_entry() {
    local candidate="$1"
    local shells_file="${CAELESTIA_SHELLS_FILE:-/etc/shells}"
    local entry canonical_candidate canonical_entry

    canonical_candidate="$(readlink -f -- "$candidate" 2>/dev/null || printf '%s\n' "$candidate")"
    if [[ ! -r "$shells_file" ]]; then
        printf '%s\n' "$canonical_candidate"
        return 0
    fi

    # pam_shells compares the passwd shell literally against /etc/shells, so never hand it a
    # symlinked path such as /usr/sbin/zsh when the list only names /usr/bin/zsh.
    while IFS= read -r entry || [[ -n "$entry" ]]; do
        [[ -z "$entry" || "$entry" == \#* ]] && continue
        if [[ "$entry" == "$candidate" || "$entry" == "$canonical_candidate" ]]; then
            printf '%s\n' "$entry"
            return 0
        fi
        canonical_entry="$(readlink -f -- "$entry" 2>/dev/null || printf '%s\n' "$entry")"
        if [[ "$canonical_entry" == "$canonical_candidate" ]]; then
            printf '%s\n' "$entry"
            return 0
        fi
    done < "$shells_file"

    return 1
}

tweak_default_shell() {
    local target_shell="${DEFAULT_SHELL:-zsh}"
    info "Setting default shell to $target_shell..."

    if command -v "$target_shell" >/dev/null 2>&1; then
        local shell_path login_shell
        shell_path="$(command -v "$target_shell")"
        if login_shell="$(login_shell_entry "$shell_path")"; then
            shell_path="$login_shell"
        else
            warn "$shell_path is not listed in /etc/shells. Skipping login shell change."
            login_shell=""
        fi

        local current_shell
        current_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
        if [[ -z "$current_shell" ]]; then
            current_shell="$SHELL"
        fi

        if [[ -z "$login_shell" ]]; then
            :
        elif [[ "$current_shell" == "$login_shell" ]]; then
            info "Shell is already set to $shell_path. Skipping chsh."
        elif fresh_install_only "the login shell"; then
            local shell_state="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/previous_shell.txt"
            if [[ -n "$current_shell" && ! -f "$shell_state" ]]; then
                mkdir -p "$(dirname -- "$shell_state")"
                printf '%s\n' "$current_shell" > "$shell_state" 2>/dev/null || true
            fi
            caelestia_sudo_quiet chsh -s "$login_shell" "$(id -un)" 2>/dev/null || warn "Failed to change shell without prompting. You may need to run 'sudo chsh -s $login_shell $(id -un)' manually."
        fi

        local konsole_profile_dir="$HOME/.local/share/konsole"
        mkdir -p "$konsole_profile_dir"

        local profiles_found=0
        for profile in "$konsole_profile_dir"/*.profile; do
            if [[ -f "$profile" ]]; then
                kwriteconfig6 --file "$profile" --group "General" --key "Command" "$shell_path"
                profiles_found=1
            fi
        done

        if [[ $profiles_found -eq 0 ]]; then
            kwriteconfig6 --file "$konsole_profile_dir/Profile 1.profile" --group "General" --key "Name" "Profile 1"
            kwriteconfig6 --file "$konsole_profile_dir/Profile 1.profile" --group "General" --key "Command" "$shell_path"
            kwriteconfig6 --file "$HOME/.config/konsolerc" --group "Desktop Entry" --key "DefaultProfile" "Profile 1.profile"
        fi
    else
        warn "$target_shell is not installed, skipping shell change."
    fi

    ok "Shell configuration applied."
}

tweak_default_terminal() {
    fresh_install_only "the default terminal" || return 0
    info "Setting Konsole as the default terminal..."
    kwriteconfig6 --file kdeglobals --group General --key TerminalApplication "konsole" 2>/dev/null || true
    kwriteconfig6 --file kdeglobals --group General --key TerminalService "org.kde.konsole.desktop" 2>/dev/null || true
    ok "Konsole set as the default terminal."
}

tweak_user_avatar_symlinks() {
    if [[ -e "$HOME/.face.icon" || -L "$HOME/.face.icon" ]]; then
        # shellcheck disable=SC2088
        info "~/.face.icon already exists. Skipping avatar setup."
        return 0
    fi

    if [[ -e "$HOME/.face" ]] && [[ ! -L "$HOME/.face" ]]; then
        # shellcheck disable=SC2088
        info "~/.face is a file of your own. Skipping avatar setup."
        return 0
    fi

    info "Setting up user profile picture symlinks..."

    local user_name="${USER:-$(id -un)}"
    local account_icon="/var/lib/AccountsService/icons/$user_name"

    if [[ -f "$account_icon" ]]; then
        ln -sf "$account_icon" "$HOME/.face"
        ln -sf "$account_icon" "$HOME/.face.icon"
        info "Linked $account_icon -> $HOME/.face"
        info "Linked $account_icon -> $HOME/.face.icon"
        ok "User profile picture symlinks configured."
    else
        info "No AccountsService avatar found at $account_icon. Skipping."
    fi
}

if [[ "${1:-}" == "--list" ]]; then
    echo
    echo "Available tweaks:"
    declare -F | awk '/^declare -f tweak_/ {print "  ", substr($3, 7)}' | sed 's/_/ /g'
    echo
    exit 0
fi

tweak_disable_kde_osd
tweak_five_desktops
tweak_remove_panels
tweak_no_splash_screen
tweak_default_shell
tweak_default_terminal
tweak_default_scheme
tweak_user_avatar_symlinks
tweak_reload_kde

echo
ok "All system tweaks applied."
echo
