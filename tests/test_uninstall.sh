#!/usr/bin/env bash
# suite: isolated

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNINSTALL_SCRIPT="$REPO_ROOT/uninstall.sh"

nopasswd_sudo_stub() {
    local dir="$1" log="$2"
    stub_bin "$dir" sudo "
printf 'sudo %s\n' \"\$*\" >> '$log'
args=()
seen_command=0
for arg in \"\$@\"; do
    if [ \"\$seen_command\" -eq 1 ]; then
        args+=(\"\$arg\")
        continue
    fi
    case \"\$arg\" in
        -n|-A|-S|-v|--non-interactive) ;;
        -*) ;;
        *) args+=(\"\$arg\"); seen_command=1 ;;
    esac
done
if [ \${#args[@]} -eq 0 ]; then
    for arg in \"\$@\"; do
        if [ \"\$arg\" = -v ]; then
            printf 'sudo: a password is required\n' >&2
            exit 1
        fi
    done
    exit 0
fi
exec \"\${args[@]}\""
    printf '%s\n' "$dir/sudo"
}

make_uninstall_sandbox() {
    local tmp="$1"
    local home="$tmp/home"
    local bin="$tmp/bin"
    mkdir -p \
        "$home/.config/quickshell/caelestia" \
        "$home/.config/caelestia" \
        "$home/.config/Caelestia" \
        "$home/.config/systemd/user" \
        "$home/.config/environment.d" \
        "$home/.config/plasma-workspace/env" \
        "$home/.local/bin" \
        "$home/.local/lib/caelestia" \
        "$home/.local/lib/qt6/qml/Caelestia" \
        "$home/.local/lib/qt6/qml/M3Shapes" \
        "$home/.local/share/caelestia" \
        "$home/.local/share/applications" \
        "$home/.local/share/kwin/scripts/quickshell-kde-bridge" \
        "$home/.cache/Caelestia/caelestia-shell" \
        "$home/.cache/caelestia-shell" \
        "$home/.local/state/caelestia" \
        "$bin"

    printf '{"bar":{}}\n' > "$home/.config/caelestia/shell.json"
    printf '[]\n'          > "$home/.config/caelestia/keybinds.json"
    printf '{}\n'          > "$home/.config/caelestia/cli.json"
    printf '{"kwin":{}}\n' > "$home/.config/caelestia/stolen-shortcuts.json"
    printf '{"edges":{}}\n' > "$home/.config/caelestia/stolen-screen-edges.json"
    printf '{}\n'          > "$home/.config/Caelestia/caelestia-shell.conf"
    printf 'cache\n'       > "$home/.cache/Caelestia/caelestia-shell/qmlcache"
    printf 'cache\n'       > "$home/.cache/caelestia-shell/qmlcache"
    printf '# user bashrc\nexport PATH=$HOME/.local/bin:$PATH\n' > "$home/.bashrc"
    printf '#!/bin/sh\n' > "$home/.local/bin/caelestia"
    printf '# caelestia\n' > "$home/.config/environment.d/caelestia.conf"
    printf '#!/bin/sh\n' > "$home/.config/plasma-workspace/env/caelestia.sh"
    printf '[Desktop Entry]\nX-KDE-Wayland-Interfaces=x\n' \
        > "$home/.local/share/applications/quickshell.desktop"

    local name
    for name in systemctl pkill kpackagetool6 \
                qdbus6 qdbus kbuildsycoca6 update-desktop-database lookandfeeltool \
                gpasswd udevadm pgrep dnf apt-get yay pacman rpm dpkg \
                fc-cache update-mime-database xdg-desktop-menu; do
        stub_bin "$bin" "$name" 'exit 0'
    done
    recording_stub "$bin" kwriteconfig6 "$tmp/kwriteconfig.log"
    stub_bin "$bin" kreadconfig6 '
case "$*" in
    *"activate application launcher"*) printf "none,Meta,Activate Application Launcher\n" ;;
    *KrohnkiteFocusUp*)               printf "none,Ctrl+Alt+Up,Focus Up\n" ;;
    *)                                printf "\n" ;;
esac'
    recording_stub "$bin" chsh "$tmp/chsh.log"
    stub_bin "$bin" getent "printf 'camus:x:1000:1000::/home/camus:/usr/bin/fish\n'"
    nopasswd_sudo_stub "$bin" "$tmp/sudo.log" >/dev/null
    printf '%s\n' "$bin"
}

run_uninstall_with_answers() {
    local tmp="$1" answers="$2"
    shift 2
    local home="$tmp/home" bin="$tmp/bin"

    (
        cd "$REPO_ROOT" || exit 1
        printf '%b' "$answers" \
            | env -i \
                HOME="$home" \
                PATH="$bin:/usr/bin:/bin" \
                TMPDIR="$tmp" \
                CAELESTIA_SUDO_PRIMED=1 \
                CAELESTIA_SUDO_BIN="$bin/sudo" \
                CAELESTIA_SUDO_MEDIATED=1 \
                CAELESTIA_SUDO_SHIM="$bin/sudo" \
                "$@" \
                bash "$UNINSTALL_SCRIPT" >"$tmp/uninstall.log" 2>&1
    )
    printf '%s\n' "$?"
}

run_uninstall_in_sandbox() {
    local tmp="$1"
    shift
    run_uninstall_with_answers "$tmp" 'y\nn\nn\nn\n' "$@"
}

test_the_uninstaller_removes_stranded_shortcut_recovery_files() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    status="$(run_uninstall_in_sandbox "$tmp")"

    assert_status 0 "$status" "a plain uninstall should complete"

    assert_file_missing "$home/.config/caelestia/stolen-shortcuts.json"
    assert_file_missing "$home/.config/caelestia/stolen-screen-edges.json"
    assert_file_exists "$home/.config/caelestia/shell.json"
    assert_file_exists "$home/.config/caelestia/keybinds.json"
    assert_file_missing "$home/.cache/Caelestia"
    assert_file_missing "$home/.cache/caelestia-shell"
    assert_file_missing "$home/.config/Caelestia"

    assert_not_contains "$(cat "$tmp/kwriteconfig.log" 2>/dev/null)" "kglobalshortcutsrc" \
        "an empty record must not touch the global shortcuts"
}

test_the_uninstaller_restores_the_shortcuts_the_shell_took_over() {
    local tmp status home writes
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    cat > "$home/.config/caelestia/stolen-shortcuts.json" <<'EOF'
[
    {
        "action": "activate application launcher",
        "actionFriendlyName": "Activate Application Launcher",
        "component": "plasmashell",
        "componentFriendlyName": "Plasma",
        "keys": [
            "Meta"
        ]
    },
    {
        "action": "KrohnkiteFocusUp",
        "actionFriendlyName": "Focus Up",
        "component": "kwin",
        "componentFriendlyName": "KWin",
        "keys": [
            "Meta+Up",
            "Meta+K"
        ]
    },
    {
        "action": "_launch",
        "actionFriendlyName": "Launch",
        "component": "krunner.desktop",
        "componentFriendlyName": "KRunner",
        "keys": [
            "Meta+Space"
        ]
    }
]
EOF

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a plain uninstall should complete"

    writes="$(cat "$tmp/kwriteconfig.log" 2>/dev/null)"
    assert_contains "$writes" \
        "--file kglobalshortcutsrc --group plasmashell --key activate application launcher Meta,Meta,Activate Application Launcher" \
        "a cleared binding must come back with the action's own default and label"
    assert_contains "$writes" \
        "--file kglobalshortcutsrc --group kwin --key KrohnkiteFocusUp $(printf 'Meta+Up\tMeta+K')" \
        "every recorded sequence must be restored, tab separated as kglobalaccel writes it"
    assert_contains "$writes" \
        "--file kglobalshortcutsrc --group services --group krunner.desktop --key _launch Meta+Space" \
        "a service shortcut must go back under the services group"

    assert_file_missing "$home/.config/caelestia/stolen-shortcuts.json"
}

test_the_uninstaller_finds_the_shortcut_record_under_xdg_config_home() {
    local tmp status home xdg
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    xdg="$tmp/xdg-config"
    mkdir -p "$xdg/caelestia"

    cat > "$xdg/caelestia/stolen-shortcuts.json" <<'EOF'
[
    {
        "action": "activate application launcher",
        "actionFriendlyName": "Activate Application Launcher",
        "component": "plasmashell",
        "componentFriendlyName": "Plasma",
        "keys": [
            "Meta"
        ]
    }
]
EOF

    status="$(run_uninstall_in_sandbox "$tmp" "XDG_CONFIG_HOME=$xdg")"
    assert_status 0 "$status" "a plain uninstall should complete"

    assert_contains "$(cat "$tmp/kwriteconfig.log" 2>/dev/null)" \
        "--group plasmashell --key activate application launcher Meta,Meta,Activate Application Launcher" \
        "the record under XDG_CONFIG_HOME must drive the restore"
    assert_file_missing "$xdg/caelestia/stolen-shortcuts.json"
}

test_the_uninstaller_leaves_the_login_shell_alone_without_a_backup() {
    local tmp status
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a plain uninstall should complete"

    assert_eq "" "$(calls_to "$tmp/chsh.log" chsh)" \
        "chsh must not run without a recorded previous shell"
}

test_the_uninstaller_removes_the_installed_footprint() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    printf '# p10k colors\n' > "$home/.config/caelestia/p10k-colors.zsh"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a plain uninstall should complete"

    assert_file_missing "$home/.config/caelestia/p10k-colors.zsh"
    assert_file_missing "$home/.config/quickshell/caelestia"
    assert_file_missing "$home/.local/lib/caelestia"
    assert_file_missing "$home/.local/lib/qt6/qml/Caelestia"
    assert_file_missing "$home/.local/lib/qt6/qml/M3Shapes"
    assert_file_missing "$home/.local/share/caelestia"
    assert_file_missing "$home/.local/bin/caelestia"
    assert_file_missing "$home/.config/environment.d/caelestia.conf"
    assert_file_missing "$home/.config/plasma-workspace/env/caelestia.sh"
    assert_file_missing "$home/.local/share/kwin/scripts/quickshell-kde-bridge"
    assert_file_missing "$home/.local/state/caelestia"
}

test_the_uninstaller_keeps_shared_config_dirs_when_there_is_no_backup() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    mkdir -p "$home/.config/btop" "$home/.config/fish" "$home/.config/kitty"
    printf 'user customisation\n' > "$home/.config/btop/btop.conf"
    printf 'user fish config\n'   > "$home/.config/fish/config.fish"
    printf 'user kitty config\n'  > "$home/.config/kitty/kitty.conf"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a plain uninstall should complete"

    assert_file_exists "$home/.config/btop/btop.conf"
    assert_file_exists "$home/.config/fish/config.fish"
    assert_file_exists "$home/.config/kitty/kitty.conf"
    assert_contains "$(cat "$home/.config/btop/btop.conf")" "user customisation" \
        "a shared config dir with no backup must keep the user's own files"
}

test_the_uninstaller_leaves_an_unrelated_qml_import_path_alone() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    cat > "$home/.bashrc" <<'EOF'
export PATH="$HOME/.local/bin:$PATH"
export QML2_IMPORT_PATH=/opt/some-other-app/qml
export QML2_IMPORT_PATH="$HOME/.local/lib/qt6/qml:$HOME/.config/quickshell/caelestia"
export CAELESTIA_LIB_DIR="$HOME/.local/lib/caelestia"
EOF
    cat > "$home/.zshrc" <<'EOF'
export QML2_IMPORT_PATH=/opt/some-other-app/qml
export CAELESTIA_LIB_DIR="$HOME/.local/lib/caelestia"
EOF
    mkdir -p "$home/.config/fish"
    cat > "$home/.config/fish/config.fish" <<'EOF'
set -gx QML2_IMPORT_PATH /opt/some-other-app/qml
set -gx QML2_IMPORT_PATH "$HOME/.local/lib/qt6/qml:$HOME/.config/quickshell/caelestia"
set -gx CAELESTIA_LIB_DIR "$HOME/.local/lib/caelestia"
set -gx EDITOR vim
EOF

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a plain uninstall should complete"

    local shell_file
    for shell_file in "$home/.bashrc" "$home/.zshrc" "$home/.config/fish/config.fish"; do
        assert_contains "$(cat "$shell_file")" "/opt/some-other-app/qml" \
            "$shell_file must keep a QML2_IMPORT_PATH that is not Caelestia's"
        assert_not_contains "$(cat "$shell_file")" "CAELESTIA_LIB_DIR" \
            "$shell_file must drop Caelestia's own env var"
        assert_not_contains "$(cat "$shell_file")" "config/quickshell/caelestia" \
            "$shell_file must drop Caelestia's own QML2_IMPORT_PATH value"
    done

    assert_contains "$(cat "$home/.bashrc")" "export PATH=" \
        "unrelated bashrc lines must survive"
    assert_contains "$(cat "$home/.config/fish/config.fish")" "EDITOR vim" \
        "unrelated fish lines must survive"
}

test_the_uninstaller_survives_an_unset_user_variable() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "an uninstall without \$USER exported must complete"

    assert_file_missing "$home/.config/systemd/user/caelestia-update-checker.service"
    assert_not_contains "$(cat "$tmp/uninstall.log")" "unbound variable" \
        "no unbound-variable abort may appear in the run"
}

test_the_uninstaller_restores_the_login_shell_when_no_backup_is_selected() {
    local tmp status home backup
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    backup="$home/caelestia-kde/backups/20260101_000000"
    mkdir -p "$backup"
    printf 'install\n' > "$backup/install-backup"
    printf '/bin/sh\n' > "$backup/previous_shell.txt"

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n0\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/chsh.log" 2>/dev/null)" "chsh -s /bin/sh $(id -un)" \
        "the login shell the installer changed must be reverted even when no backup is restored"
}

test_the_uninstaller_uses_the_durable_login_shell_record() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    printf '/bin/sh\n' > "$home/.config/caelestia/previous_shell.txt"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/chsh.log" 2>/dev/null)" "chsh -s /bin/sh $(id -un)" \
        "a durable record outside the backups is enough to revert the login shell"
    assert_file_missing "$home/.config/caelestia/previous_shell.txt"
}

test_the_uninstaller_removes_the_konsole_profile_the_installer_created() {
    local tmp status home backup
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    backup="$home/caelestia-kde/backups/20260101_000000"
    mkdir -p "$backup" "$home/.local/share/konsole"
    printf 'install\n' > "$backup/install-backup"
    printf '/bin/sh\n' > "$backup/previous_shell.txt"
    printf 'konsolerc=missing\ndir=missing\n' > "$backup/konsole.state"
    printf '[General]\nName=Profile 1\nCommand=/usr/bin/fish\n' > "$home/.local/share/konsole/Profile 1.profile"
    printf '[Background]\nColor=25,23,36\n' > "$home/.local/share/konsole/rose-pine.colorscheme"
    printf '[Background]\nColor=250,244,237\n' > "$home/.local/share/konsole/rose-pine-dawn.colorscheme"
    printf '[Desktop Entry]\nDefaultProfile=Profile 1.profile\n' > "$home/.config/konsolerc"

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_file_missing "$home/.local/share/konsole/Profile 1.profile"
    assert_file_missing "$home/.local/share/konsole/rose-pine.colorscheme"
    assert_file_missing "$home/.local/share/konsole/rose-pine-dawn.colorscheme"
    assert_file_missing "$home/.config/konsolerc"
}

test_the_uninstaller_removes_unmodified_deployed_configs_without_a_backup() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    mkdir -p "$home/.config/btop" "$home/.config/kitty" "$home/.cache/caelestia-kde/deployed"
    printf 'default\n' > "$home/.config/btop/btop.conf"
    printf 'custom\n' > "$home/.config/kitty/kitty.conf"
    local stamp
    stamp="$(
        cd "$home/.config/btop" || exit 1
        find . -type f -print0 | sort -z | while IFS= read -r -d '' file; do sha256sum "$file"; done
    )"
    stamp="$(printf '%s\n' "$stamp" | sha256sum | awk '{print $1}')"
    printf '%s\n' "$stamp" > "$home/.cache/caelestia-kde/deployed/btop.sha256"
    printf 'not-the-kitty-checksum\n' > "$home/.cache/caelestia-kde/deployed/kitty.sha256"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    assert_file_missing "$home/.config/btop"
    assert_file_exists "$home/.config/kitty/kitty.conf"
    assert_contains "$(cat "$tmp/uninstall.log")" "Removed btop (unmodified since install)" \
        "Caelestia's own unmodified config must not be left behind"
}

test_the_uninstaller_defaults_to_a_clean_backup_over_a_themed_one() {
    local tmp status home clean themed
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    clean="$home/caelestia-kde/backups/20260101_000000"
    themed="$home/caelestia-kde/backups/20260202_000000"
    mkdir -p "$clean" "$themed/.config"
    printf 'install\n' > "$clean/install-backup"
    printf '/bin/sh\n' > "$clean/previous_shell.txt"
    printf 'install\n' > "$themed/install-backup"
    printf '[org.kde.kdecoration2]\nlibrary=org.kde.darkly\ntheme=@darkly\n' > "$themed/.config/kwinrc"
    printf '[KDE]\nwidgetStyle=Darkly\n' > "$themed/.config/kdeglobals"

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/chsh.log" 2>/dev/null)" "chsh -s /bin/sh $(id -un)" \
        "the clean pre-install backup must be the default, not the newer themed one"
    assert_not_contains "$(cat "$tmp/uninstall.log")" "already themed desktop" \
        "the default selection must not land on the themed backup"
}

test_the_uninstaller_reapplies_stolen_shortcuts_after_a_backup_restore() {
    local tmp status home backup
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    backup="$home/caelestia-kde/backups/20260101_000000"
    mkdir -p "$backup/.config"
    printf 'install\n' > "$backup/install-backup"
    printf '/bin/sh\n' > "$backup/previous_shell.txt"
    printf '[plasmashell]\nactivate application launcher=none,Meta,Activate Application Launcher\n' \
        > "$backup/.config/kglobalshortcutsrc"
    cat > "$home/.config/caelestia/stolen-shortcuts.json" <<'EOF'
[
    {
        "action": "activate application launcher",
        "actionFriendlyName": "Activate Application Launcher",
        "component": "plasmashell",
        "componentFriendlyName": "Plasma",
        "keys": [
            "Meta"
        ]
    }
]
EOF

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/kwriteconfig.log" 2>/dev/null)" \
        "--file kglobalshortcutsrc --group plasmashell --key activate application launcher Meta,Meta,Activate Application Launcher" \
        "the keys the shell stole must be put back after the backup's shortcuts are restored"
    local restore_line shortcut_line
    restore_line="$(grep -n 'Restored kglobalshortcutsrc from backup' "$tmp/uninstall.log" | cut -d: -f1 | head -1)"
    shortcut_line="$(grep -n 'Restored 1 KDE shortcut' "$tmp/uninstall.log" | cut -d: -f1 | head -1)"
    if [[ -z "$restore_line" || -z "$shortcut_line" || "$restore_line" -ge "$shortcut_line" ]]; then
        fail "the stolen-shortcut restore must run after the backup copy (backup line ${restore_line:-none}, shortcut line ${shortcut_line:-none})"
    fi
    assert_file_missing "$home/.config/caelestia/stolen-shortcuts.json"
}

test_the_uninstaller_resets_a_decoration_that_cannot_be_restored() {
    local tmp status home backup
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    backup="$home/caelestia-kde/backups/20260101_000000"
    mkdir -p "$backup/.config"
    printf 'install\n' > "$backup/install-backup"
    printf '/bin/sh\n' > "$backup/previous_shell.txt"
    printf '[General]\nColorScheme=BreezeLight\n' > "$backup/.config/kdeglobals"
    printf '[org.kde.kdecoration2]\nlibrary=org.kde.darkly\ntheme=@darkly\n' > "$home/.config/kwinrc"
    stub_bin "$tmp/bin" kreadconfig6 '
case "$*" in
    *org.kde.kdecoration2*)          printf "org.kde.darkly\n" ;;
    *"activate application launcher"*) printf "none,Meta,Activate Application Launcher\n" ;;
    *KrohnkiteFocusUp*)              printf "none,Ctrl+Alt+Up,Focus Up\n" ;;
    *)                               printf "\n" ;;
esac'

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/kwriteconfig.log" 2>/dev/null)" \
        "--file kwinrc --group org.kde.kdecoration2 --key library org.kde.breeze" \
        "a decoration left in kwinrc without a restored kwinrc must be reset"
}

test_the_uninstaller_removes_the_shell_failure_unit() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    mkdir -p "$home/.config/systemd/user/caelestia-shell.service.d"
    printf '[Unit]\nDescription=failed\n' > "$home/.config/systemd/user/caelestia-shell-failed.service"
    printf '[Service]\n' > "$home/.config/systemd/user/caelestia-shell.service.d/no-mangohud.conf"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    assert_file_missing "$home/.config/systemd/user/caelestia-shell-failed.service"
    assert_file_missing "$home/.config/systemd/user/caelestia-shell.service.d"
}

test_the_uninstaller_removes_migrated_kwin_rules_and_keeps_user_order() {
    local tmp status home log
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    cat > "$home/.config/kwinrulesrc" <<'EOF'
[General]
Order=caelestia-xwaylandvideobridge,user-rule

[caelestia-xwaylandvideobridge]
decorationpolicy=none
decorationpolicyrule=2

[user-rule]
Description=My rule
noborder=false
EOF
    stub_bin "$tmp/bin" kreadconfig6 '
case "$*" in
    *"--key Order"*)                    printf "caelestia-xwaylandvideobridge,user-rule\n" ;;
    *"activate application launcher"*)  printf "none,Meta,Activate Application Launcher\n" ;;
    *KrohnkiteFocusUp*)                 printf "none,Ctrl+Alt+Up,Focus Up\n" ;;
    *)                                  printf "\n" ;;
esac'

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    log="$tmp/kwriteconfig.log"
    assert_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group caelestia-xwaylandvideobridge --key decorationpolicy --delete" \
        "a rule key renamed by KWin must still be removed"
    assert_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group caelestia-xwaylandvideobridge --key decorationpolicyrule --delete" \
        "a rule key renamed by KWin must still be removed"
    assert_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group General --key Order user-rule" \
        "other rules must stay in the migrated Order index"
    assert_not_contains "$(cat "$log" 2>/dev/null)" \
        "--group General --key Order --delete" \
        "the Order index must stay when user rules remain"
}

test_the_uninstaller_deletes_a_migrated_order_index_that_only_lists_caelestia_rules() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    printf '[General]\nOrder=caelestia-xwaylandvideobridge\n\n[caelestia-xwaylandvideobridge]\ndecorationpolicy=none\n' \
        > "$home/.config/kwinrulesrc"
    stub_bin "$tmp/bin" kreadconfig6 '
case "$*" in
    *"--key Order"*)                    printf "caelestia-xwaylandvideobridge\n" ;;
    *"activate application launcher"*)  printf "none,Meta,Activate Application Launcher\n" ;;
    *KrohnkiteFocusUp*)                 printf "none,Ctrl+Alt+Up,Focus Up\n" ;;
    *)                                  printf "\n" ;;
esac'

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/kwriteconfig.log" 2>/dev/null)" \
        "--file kwinrulesrc --group General --key Order --delete" \
        "an Order index left with only Caelestia rules must be deleted"
}

test_the_uninstaller_prefers_the_newest_clean_backup_across_roots() {
    local tmp status home older newer checkout
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    older="$home/caelestia-kde/backups/20260101_000000"
    checkout="$home/a-checkout"
    newer="$checkout/backups/20261219_000000"
    mkdir -p "$older" "$newer" "$home/.config/quickshell/caelestia"
    printf 'install\n' > "$older/install-backup"
    printf '/bin/sh\n' > "$older/previous_shell.txt"
    printf 'install\n' > "$newer/install-backup"
    printf '/bin/bash\n' > "$newer/previous_shell.txt"
    printf '%s\n' "$checkout" > "$home/.config/quickshell/caelestia/.checkout"

    status="$(run_uninstall_with_answers "$tmp" 'y\nn\n\nn\n')"
    assert_status 0 "$status" "the uninstall should complete"

    assert_contains "$(cat "$tmp/chsh.log" 2>/dev/null)" "chsh -s /bin/bash $(id -un)" \
        "the newest clean backup must win regardless of which checkout holds it"
}

test_the_uninstaller_counts_kept_rules_with_a_migrated_order_index() {
    local tmp status home log
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"

    cat > "$home/.config/kwinrulesrc" <<'EOF'
[General]
rules=user-rule
Order=caelestia-xwaylandvideobridge

[user-rule]
Description=Keep me
EOF
    stub_bin "$tmp/bin" kreadconfig6 '
case "$*" in
    *"--key rules"*)                    printf "user-rule\n" ;;
    *"--key Order"*)                    printf "caelestia-xwaylandvideobridge\n" ;;
    *"activate application launcher"*)  printf "none,Meta,Activate Application Launcher\n" ;;
    *KrohnkiteFocusUp*)                 printf "none,Ctrl+Alt+Up,Focus Up\n" ;;
    *)                                  printf "\n" ;;
esac'

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    log="$tmp/kwriteconfig.log"
    assert_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group General --key Order --delete" \
        "a migrated index with only Caelestia rules must be deleted"
    assert_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group General --key count 1" \
        "the legacy rules list that still has a user rule must keep its count"
    assert_not_contains "$(cat "$log" 2>/dev/null)" \
        "--file kwinrulesrc --group General --key count --delete" \
        "the kept rule's count must not be deleted"
}

test_the_uninstaller_keeps_the_shell_record_when_chsh_fails() {
    local tmp status home record
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    record="$home/.config/caelestia/previous_shell.txt"
    printf '/bin/sh\n' > "$record"
    stub_bin "$tmp/bin" chsh 'exit 1'

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "a failed chsh must not abort the uninstall"

    assert_contains "$(cat "$tmp/uninstall.log")" "Could not change login shell" \
        "the failure should be reported"
    assert_file_exists "$record" "the durable shell record must stay for a retry"
}

test_the_uninstaller_leaves_konsole_files_alone_without_any_record() {
    local tmp status home
    tmp="$(new_tmpdir)"
    make_uninstall_sandbox "$tmp" >/dev/null
    home="$tmp/home"
    mkdir -p "$home/.local/share/konsole"
    printf '[General]\nName=Profile 1\nCommand=/usr/bin/fish\n' > "$home/.local/share/konsole/Profile 1.profile"
    printf '[Desktop Entry]\nDefaultProfile=Profile 1.profile\n' > "$home/.config/konsolerc"

    status="$(run_uninstall_in_sandbox "$tmp")"
    assert_status 0 "$status" "the uninstall should complete"

    assert_file_exists "$home/.config/konsolerc" \
        "a konsolerc with no install record behind it must not be treated as installer output"
    assert_file_exists "$home/.local/share/konsole/Profile 1.profile" \
        "the same goes for a Konsole profile"
}

run_tests
