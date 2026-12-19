#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/log.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/privileges.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/packages.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/skwd-wall.sh"

test_skwd_wall_present_checks_path() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        export -f package_present

        # Neither binary nor plasma plugin present
        if skwd_wall_present; then
            exit 1
        fi

        # Only binary present
        printf '#!/bin/sh\necho "skwd-wall 1.0.0"\n' > "$tmp/bin/skwd-wall-v2"
        chmod +x "$tmp/bin/skwd-wall-v2"
        if skwd_wall_present; then
            exit 2
        fi

        # Both binary and plasma plugin present
        mkdir -p "$tmp/.local/share/plasma/wallpapers/org.skwd.wall.plasma"
        if ! skwd_wall_present; then
            exit 3
        fi
    ) || fail "skwd_wall_present check failed"
}

test_ensure_skwd_wall_reports_success_when_present() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho "skwd-wall 1.0.0"\n' > "$tmp/bin/skwd-wall-v2"
    chmod +x "$tmp/bin/skwd-wall-v2"
    mkdir -p "$tmp/.local/share/plasma/wallpapers/org.skwd.wall.plasma"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=arch
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        export -f package_present
        systemctl() { return 0; }
        export -f systemctl
        ensure_skwd_drawing_model() { return 0; }
        export -f ensure_skwd_drawing_model
        if ! ensure_skwd_wall; then
            exit 1
        fi
    ) || fail "ensure_skwd_wall should succeed when skwd-wall is present"
}

test_install_skwd_wall_arch_calls_yay() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=arch
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        yay() {
            if [[ "$*" == *"-S"* && "$*" == *"skwd-wall-v2-bin"* ]]; then
                printf '#!/bin/sh\necho "skwd-wall 1.0.0"\n' > "$tmp/bin/skwd-wall-v2"
                chmod +x "$tmp/bin/skwd-wall-v2"
                mkdir -p "$tmp/.local/share/plasma/wallpapers/org.skwd.wall.plasma"
                return 0
            fi
            return 1
        }
        export -f yay
        package_present() { return 1; }
        export -f package_present
        systemctl() { return 0; }
        export -f systemctl

        if ! install_skwd_wall_arch; then
            exit 1
        fi
    ) || fail "install_skwd_wall_arch should succeed via yay prebuilt"

    assert_file_exists "$tmp/bin/skwd-wall-v2" "skwd-wall-v2 binary should be present"
}

test_ensure_skwd_drawing_model_installs_arch_package() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/share/skwd-deck/models/drawing"

    (
        HOME="$tmp"
        BASE_DISTRO=arch
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_DRAWING_HOME="$tmp/share/skwd-deck/models/drawing"
        yay() {
            if [[ "$*" == *"-S"* && "$*" == *"skwd-drawing-model"* ]]; then
                printf '{}\n' > "$SKWD_DRAWING_HOME/pack.json"
                return 0
            fi
            return 1
        }
        export -f yay
        package_present() { return 1; }
        export -f package_present

        if ! ensure_skwd_drawing_model; then
            exit 1
        fi
    ) || fail "ensure_skwd_drawing_model should install the drawing model pack"

    assert_file_exists "$tmp/share/skwd-deck/models/drawing/pack.json" \
        "drawing model manifest should be present after install"
}

test_install_skwd_wall_fedora_calls_dnf() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=fedora
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        caelestia_sudo() {
            if [[ "$1" == "dnf" ]]; then
                printf '#!/bin/sh\necho "skwd-wall 1.0.0"\n' > "$tmp/bin/skwd-wall-v2"
                chmod +x "$tmp/bin/skwd-wall-v2"
                mkdir -p "$tmp/.local/share/plasma/wallpapers/org.skwd.wall.plasma"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo
        package_present() { return 1; }
        export -f package_present
        systemctl() { return 0; }
        export -f systemctl

        if ! install_skwd_wall_fedora; then
            exit 1
        fi
    ) || fail "install_skwd_wall_fedora should succeed via dnf"

    assert_file_exists "$tmp/bin/skwd-wall-v2" "skwd-wall-v2 binary should be present after dnf install"
}

test_skwd_wall_binary_present_ignores_legacy_skwd_wall() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho legacy\n' > "$tmp/bin/skwd-wall"
    chmod +x "$tmp/bin/skwd-wall"

    (
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { return 1; }
        if skwd_wall_binary_present; then
            exit 1
        fi
    ) || fail "legacy skwd-wall must not count as skwd-wall-v2"
}

test_skwd_paper_plasma_present_checks_local_qt6_plugin() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/.local/lib/qt6/qml/org/skwd/wallpaper"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/xdg-data"
        SKWD_PLASMA_DIR="$tmp/empty-plasma"
        SKWD_QML_DIR="$tmp/empty-qml"
        package_present() { return 1; }
        : > "$tmp/.local/lib/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so"
        if ! skwd_paper_plasma_present; then
            exit 1
        fi
    ) || fail "skwd_paper_plasma_present should find the local Qt6 QML plugin"
}

test_ensure_skwd_wall_reports_unsupported_debian() {
    local tmp rc
    tmp="$(new_tmpdir)"
    rc=0
    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=debian
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        record_failed_package() { printf '%s\n' "$1" >> "$tmp/failed"; }
        ensure_skwd_wall
    ) || rc=$?

    assert_eq 2 "$rc" "ensure_skwd_wall should report skwd-wall unsupported on Debian"
    assert_file_missing "$tmp/failed" "unsupported Debian must not record skwd-wall as failed"
}

test_install_skwd_paper_plasma_source_uses_home_local_prefix() {
    local tmp expected_commit
    tmp="$(new_tmpdir)"
    expected_commit="$(sed -n 's/^SKWD_PAPER_PLASMA_COMMIT="\([^"]*\)"$/\1/p' "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/skwd-wall.sh")"
    mkdir -p "$tmp/bin" "$tmp/home" "$tmp/plasma" "$tmp/qml"

    (
        HOME="$tmp/home"
        XDG_DATA_HOME="$tmp/xdg-data"
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        cmake_prefix=""
        package_present() { return 1; }
        git() {
            if [[ "$1" == "clone" ]]; then
                mkdir -p "${!#}"
                return 0
            fi
            if [[ "$1" == "-C" && "$3" == "rev-parse" && "$4" == "HEAD" ]]; then
                printf '%s\n' "$expected_commit"
                return 0
            fi
            return 1
        }
        cmake() {
            local arg
            case " $* " in
                *" -S "*)
                    for arg in "$@"; do
                        case "$arg" in
                            -DCMAKE_INSTALL_PREFIX=*) cmake_prefix="${arg#*=}" ;;
                        esac
                    done
                    return 0
                    ;;
                *" --install "*)
                    mkdir -p "$cmake_prefix/share/plasma/wallpapers/org.skwd.wall.plasma" \
                        "$cmake_prefix/lib/qt6/qml/org/skwd/wallpaper"
                    : > "$cmake_prefix/lib/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so"
                    return 0
                    ;;
                *) return 0 ;;
            esac
        }
        if ! install_skwd_paper_plasma_source; then
            exit 1
        fi
    ) || fail "install_skwd_paper_plasma_source should install into ~/.local"

    assert_file_exists "$tmp/home/.local/lib/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so" \
        "QML plugin should be installed under ~/.local/lib/qt6/qml"
    assert_is_dir "$tmp/home/.local/share/plasma/wallpapers/org.skwd.wall.plasma" \
        "wallpaper package should be installed under ~/.local/share"
}

test_install_skwd_wall_fedora_requests_reboot_for_staged_ostree() {
    local tmp rc
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"
    rc=0
    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=fedora
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        rpm-ostree() {
            case " $* " in
                *" --apply-live "*) return 1 ;;
                *) return 0 ;;
            esac
        }
        dnf() { return 0; }
        dnf5() { return 0; }
        caelestia_sudo() { "$@"; }
        install_skwd_wall_fedora
    ) || rc=$?

    assert_eq 3 "$rc" "staged rpm-ostree install should report that a reboot is required"
}

test_install_skwd_wall_fedora_apply_live_requests_reboot_when_not_visible() {
    local tmp rc
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"
    rc=0
    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=fedora
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        rpm-ostree() { return 0; }
        dnf() { return 0; }
        dnf5() { return 0; }
        caelestia_sudo() { "$@"; }
        install_skwd_wall_fedora
    ) || rc=$?

    assert_eq 3 "$rc" "apply-live should report reboot when the installed pieces are not visible yet"
}

test_install_skwd_wall_fedora_fallback_installs_lens() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/plasma" "$tmp/qml"

    (
        HOME="$tmp"
        XDG_DATA_HOME="$tmp/.local/share"
        BASE_DISTRO=fedora
        PATH="$tmp/bin:/usr/bin:/bin"
        SKWD_PLASMA_DIR="$tmp/plasma"
        SKWD_QML_DIR="$tmp/qml"
        package_present() { return 1; }
        rpm-ostree() { return 1; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/dnf.log"
            case "$*" in
                "dnf install -y skwd-wall-v2 skwd-lens skwd-drawing-model skwd-paper-plasma") return 1 ;;
                "dnf install -y skwd-wall-v2")
                    printf '#!/bin/sh\necho "skwd-wall 1.0.0"\n' > "$tmp/bin/skwd-wall-v2"
                    chmod +x "$tmp/bin/skwd-wall-v2"
                    return 0
                    ;;
                "dnf install -y skwd-paper-plasma")
                    mkdir -p "$tmp/.local/share/plasma/wallpapers/org.skwd.wall.plasma"
                    return 0
                    ;;
                "dnf install -y skwd-lens") return 0 ;;
                "dnf5 copr enable -y piixini/skwd-wall-v2"|"dnf copr enable -y piixini/skwd-wall-v2") return 0 ;;
                *) return 1 ;;
            esac
        }
        systemctl() { return 0; }
        if ! install_skwd_wall_fedora; then
            exit 1
        fi
    ) || fail "install_skwd_wall_fedora fallback should succeed"

    assert_file_contains "$tmp/dnf.log" "dnf install -y skwd-lens" \
        "dnf fallback should still install skwd-lens"
}

run_tests
