#!/usr/bin/env bash

source "$(dirname "${BASH_SOURCE[0]}")/download.sh"
source "$(dirname "${BASH_SOURCE[0]}")/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/install-fs.sh"

cava_state() {
    local version=""
    if command -v pkg-config >/dev/null 2>&1; then
        version="$(pkg-config --modversion libcava 2>/dev/null || pkg-config --modversion cava 2>/dev/null || true)"
    fi
    if [[ -n "$version" ]]; then
        printf '%s\n' "$version"
    elif [[ -f /usr/include/cava/cavacore.h ]]; then
        printf 'sdk\n'
    else
        printf 'none\n'
    fi
}

cava_sdk_installed() {
    [[ "$(cava_state)" != "none" ]]
}

linguist_tools_available() {
    local fallback="${CAELESTIA_LRELEASE_FALLBACK:-/usr/lib/qt6/bin/lrelease}"

    command -v lrelease >/dev/null 2>&1 || [[ -x "$fallback" ]]
}

install_linguist_tools() {
    local distro="${1:-}"

    if linguist_tools_available; then
        return 0
    fi

    case "$distro" in
        arch) caelestia_sudo pacman -S --needed --noconfirm qt6-tools ;;
        fedora) caelestia_sudo dnf install -y qt6-qttools-devel ;;
        debian) caelestia_sudo apt-get install -y qt6-l10n-tools qt6-tools-dev ;;
        *) return 1 ;;
    esac
}

install_cava_sdk() {
    local distro="${1:-}"

    local asset_suffix
    case "$distro" in
        arch) asset_suffix="arch" ;;
        fedora) asset_suffix="fedora" ;;
        debian|ubuntu) asset_suffix="ubuntu" ;;
        *) return 1 ;;
    esac

    local arch="${CAELESTIA_TARGET_ARCH:-}"
    if [[ -z "$arch" ]]; then
        arch="$(uname -m 2>/dev/null || echo "x86_64")"
    fi

    local url="https://github.com/ladybug-me/cava/releases/download/continuous/cava-${arch}-${asset_suffix}.tar.gz"
    local archive
    archive="$(mktemp)"

    if ! fetch_verified_asset "$url" "$archive" "" unpack; then
        rm -f "$archive"
        return 1
    fi

    if ! archive_entries_are_safe "$archive"; then
        warn "Refusing to unpack $url: the archive has setuid, setgid or escaping entries."
        rm -f "$archive"
        return 1
    fi

    local stage status=0
    stage="$(mktemp -d)" || {
        rm -f "$archive"
        return 1
    }
    mkdir -p "$stage/usr" || {
        rm -rf "$stage" "$archive"
        return 1
    }
    if ! tar --no-same-owner --no-same-permissions --exclude=bin --exclude='bin/*' \
        -C "$stage/usr" -xzf "$archive" 2>/dev/null; then
        rm -rf "$stage" "$archive"
        return 1
    fi
    rm -f "$archive"

    if ! privileged_copy_tree "$stage" / prefix \
        usr/include/cava/ \
        usr/include/cavacore.h \
        usr/lib/pkgconfig/libcava.pc \
        usr/lib/pkgconfig/cava.pc \
        usr/lib/libcava.a \
        usr/lib/libcava.so; then
        status=1
    fi
    rm -rf "$stage"
    return "$status"
}
