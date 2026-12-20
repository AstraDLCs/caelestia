#!/usr/bin/env bash
# The KDE files uninstall.sh restores by name. konsave also stores them inside its
# .knsv archive, but the uninstaller's manual restore path reads them from the snapshot
# itself, and that path is what a user without a working konsave relies on.
if [[ -z "${CAELESTIA_KDE_BACKUP_SOURCED:-}" ]]; then
CAELESTIA_KDE_BACKUP_SOURCED=1

backup_kde_configs() {
    local dest="$1" cfg

    [[ -n "$dest" ]] || return 1
    mkdir -p "$dest/.config" || return 1

    for cfg in \
        kdeglobals ksplashrc plasmarc kwinrc kwinrulesrc kcminputrc darklyrc \
        kglobalshortcutsrc plasmanotifyrc powerdevilrc kmixrc \
        plasma-org.kde.plasma.desktop-appletsrc
    do
        if [[ -f "$HOME/.config/$cfg" ]]; then
            cp -p "$HOME/.config/$cfg" "$dest/.config/$cfg" 2>/dev/null || true
        fi
    done
}

fi
