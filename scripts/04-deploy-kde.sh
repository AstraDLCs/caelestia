#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/install-kind.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/escape.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/privileges.sh"

BUNDLE_DIR="${BUNDLE_DIR:?BUNDLE_DIR not set}"

BREEZE_THEME_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/breeze-theme.conf.orig"

darkly_decoration_installed() {
    local plugin_dir
    plugin_dir="$(qtpaths6 --plugin-dir 2>/dev/null || true)"
    [[ -n "$plugin_dir" && -f "$plugin_dir/org.kde.kdecoration3/org.kde.darkly.so" ]] ||
    [[ -f /usr/lib/qt6/plugins/org.kde.kdecoration3/org.kde.darkly.so ]] ||
    [[ -f /usr/local/lib/qt6/plugins/org.kde.kdecoration3/org.kde.darkly.so ]] ||
    [[ -f "${HOME}/.local/lib/qt6/plugins/org.kde.kdecoration3/org.kde.darkly.so" ]]
}

patch_breeze_login_wallpaper() {
    local image="$1"

    local escaped
    if ! escaped="$(sed_replacement "$image")"; then
        warn "Skipping the login wallpaper: the path contains a line break."
        return 0
    fi

    if ! install_is_packaged &&
        [[ -f /usr/share/sddm/themes/breeze/theme.conf ]]; then
        if [[ -L "$BREEZE_THEME_STATE" ]] || [[ ! -s "$BREEZE_THEME_STATE" ]]; then
            mkdir -p "$(dirname -- "$BREEZE_THEME_STATE")"
            local tmp_state
            tmp_state="$(mktemp "${BREEZE_THEME_STATE}.XXXXXX")"
            if ! caelestia_sudo cat /usr/share/sddm/themes/breeze/theme.conf > "$tmp_state" 2>/dev/null ||
                [[ ! -s "$tmp_state" ]]; then
                rm -f "$tmp_state"
                warn "Could not save the stock Breeze login screen configuration before changing it."
            else
                mv -f -- "$tmp_state" "$BREEZE_THEME_STATE"
            fi
        fi
        caelestia_sudo sed -i "s|^background=.*|background=$escaped|" /usr/share/sddm/themes/breeze/theme.conf 2>/dev/null || true
    fi
}

write_cliphist_service() {
    mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"

    cat > "$HOME/.local/bin/caelestia-cliphist" << 'RUNNER'
#!/bin/bash
set -uo pipefail

private_mime_types='application/x-krita-|image/x-inkscape-svg'

for helper in wl-paste cliphist; do
    command -v "$helper" >/dev/null 2>&1 || { echo "missing: $helper" >&2; exit 1; }
done

wl-paste --type text --watch cliphist store &
text_pid=$!
wl-paste --type image --watch cliphist store &
image_pid=$!

persist_pid=""
if command -v wl-clip-persist >/dev/null 2>&1; then
    wl-clip-persist --clipboard regular \
        --all-mime-type-regex "(?i)^(?!(?:${private_mime_types})).+" &
    persist_pid=$!
else
    echo "warning: missing: wl-clip-persist (continuing without clipboard persistence)" >&2
fi

trap 'kill "$text_pid" "$image_pid" ${persist_pid:+"$persist_pid"} 2>/dev/null || true; exit 0' INT TERM

exited_pid=""
while true; do
    wait -n -p exited_pid "$text_pid" "$image_pid" ${persist_pid:+"$persist_pid"}
    status=$?
    if [[ -n "$persist_pid" && "$exited_pid" == "$persist_pid" ]]; then
        if (( status != 0 )); then
            echo "warning: wl-clip-persist exited with status $status; continuing without clipboard persistence" >&2
        fi
        persist_pid=""
        continue
    fi
    break
done

kill "$text_pid" "$image_pid" ${persist_pid:+"$persist_pid"} 2>/dev/null || true
exit "$status"
RUNNER
    chmod +x "$HOME/.local/bin/caelestia-cliphist"

    cat > "$HOME/.config/systemd/user/cliphist.service" << 'UNIT'
[Unit]
Description=Clipboard history service
After=graphical-session.target

[Service]
Type=simple
ExecStart=%h/.local/bin/caelestia-cliphist
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
UNIT
}

echo
echo ""
info "Applying KDE settings"
echo ""

if [[ "${APPLY_DARKLY:-true}" == "true" ]]; then
    info "Applying Darkly plasma style..."
    kwriteconfig6 --file plasmarc --group "Theme" --key "name" "darkly" 2>/dev/null || true

    if [[ -d "/usr/share/plasma/desktoptheme/darkly" ]]; then
        mkdir -p "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/desktoptheme"
        ln -sfn "/usr/share/plasma/desktoptheme/darkly" "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/desktoptheme/Darkly" 2>/dev/null || true
        ln -sfn "/usr/share/plasma/desktoptheme/darkly" "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/desktoptheme/darkly" 2>/dev/null || true
    fi

    info "Applying Darkly application style..."
    kwriteconfig6 --file kdeglobals --group "KDE" --key "widgetStyle" "darkly" 2>/dev/null || true
    kwriteconfig6 --file kdeglobals --group "General" --key "ColorScheme" "Darkly" 2>/dev/null || true

    info "Applying Darkly window decoration..."
    if darkly_decoration_installed; then
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" \
            --key "library" "org.kde.darkly" 2>/dev/null || true
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" \
            --key "theme" "@darkly" 2>/dev/null || true
        kwriteconfig6 --file darklyrc --group "Windeco" \
            --key "DrawBorderOnMaximizedWindows" "true" 2>/dev/null || true
    else
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" \
            --key "library" "org.kde.breeze" 2>/dev/null || true
        kwriteconfig6 --file kwinrc --group "org.kde.kdecoration2" \
            --key "theme" "Breeze" 2>/dev/null || true
    fi

else
    skip "Skipping Darkly theme"
fi

if [[ "${APPLY_FONTS:-true}" == "true" ]]; then
    if command -v lookandfeeltool >/dev/null 2>&1; then
        if [[ "${APPLY_DARKLY:-true}" == "true" ]]; then
            if lookandfeeltool --list 2>/dev/null | grep -i "^darkly$" >/dev/null; then
                info "Applying custom fonts and LNF via lookandfeeltool..."
                lookandfeeltool --apply "Darkly" 2>/dev/null || true
            fi
        else
            skip "Skipping Darkly LNF as Darkly theme was opted out. (Fonts must be applied manually)"
        fi
    fi
else
    skip "Skipping custom fonts application."
fi

info "Setting up cliphist background service..."
write_cliphist_service
systemctl --user daemon-reload
systemctl --user enable --now cliphist.service 2>/dev/null || true
ok "Cliphist background service enabled."

ok "KDE settings applied."

if [[ -n "${CAELESTIA_WALLPAPERS_DIR:-}" ]]; then
    WALLS_DIR="$CAELESTIA_WALLPAPERS_DIR"
elif [[ -n "${XDG_PICTURES_DIR:-}" ]]; then
    WALLS_DIR="$XDG_PICTURES_DIR/Wallpapers"
elif command -v xdg-user-dir >/dev/null 2>&1 \
        && PICTURES_DIR="$(xdg-user-dir PICTURES 2>/dev/null)" \
        && [[ -n "$PICTURES_DIR" ]]; then
    WALLS_DIR="$PICTURES_DIR/Wallpapers"
else
    WALLS_DIR="$HOME/Pictures/Wallpapers"
fi
PACK_DEFAULT="$WALLS_DIR/caelestia-digital/a_house_in_the_snow.png"
FALLBACK_PATH="$BUNDLE_DIR/shell/assets/wallpaper.webp"

if [[ -f "$PACK_DEFAULT" ]]; then
    WALLPAPER_PATH="$PACK_DEFAULT"
else
    WALLPAPER_PATH="$FALLBACK_PATH"
fi
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
WALLPAPER_IN_USE=""
if [[ -s "$STATE_DIR/wallpaper/path.txt" ]]; then
    WALLPAPER_IN_USE="$(cat "$STATE_DIR/wallpaper/path.txt" 2>/dev/null || true)"
fi

if [[ -n "$WALLPAPER_IN_USE" && -f "$WALLPAPER_IN_USE" ]]; then
    skip "Keeping the wallpaper in use: $(basename "$WALLPAPER_IN_USE")"

    if command -v qdbus6 >/dev/null 2>&1; then
        WALLPAPER_URL="$(js_string "file://$WALLPAPER_IN_USE")"
        qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
            var allDesktops = desktops();
            for (i=0; i < allDesktops.length; i++) {
                d = allDesktops[i];
                d.wallpaperPlugin = 'org.kde.image';
                d.currentConfigGroup = Array('Wallpaper', 'org.kde.image', 'General');
                d.writeConfig('Image', '$WALLPAPER_URL');
            }
        " 2>/dev/null || true
    fi

    patch_breeze_login_wallpaper "$WALLPAPER_IN_USE"
elif [[ -f "$WALLPAPER_PATH" ]]; then
    info "Setting default wallpaper to $(basename "$WALLPAPER_PATH")..."
    WALLPAPER_URL="$(js_string "file://$WALLPAPER_PATH")"
    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
        var allDesktops = desktops();
        for (i=0; i < allDesktops.length; i++) {
            d = allDesktops[i];
            d.wallpaperPlugin = 'org.kde.image';
            d.currentConfigGroup = Array('Wallpaper', 'org.kde.image', 'General');
            d.writeConfig('Image', '$WALLPAPER_URL');
        }
    " 2>/dev/null || true
    mkdir -p "$STATE_DIR/wallpaper"
    echo "$WALLPAPER_PATH" > "$STATE_DIR/wallpaper/path.txt"

    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file kscreenlockerrc --group Greeter --key WallpaperPlugin "org.kde.image" 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group org.kde.image --group General --key Image "file://$WALLPAPER_PATH" 2>/dev/null || true
    fi

    patch_breeze_login_wallpaper "$WALLPAPER_PATH"
fi
