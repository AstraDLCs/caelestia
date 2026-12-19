#!/usr/bin/env bash
if [[ -z "${CAELESTIA_SKWD_WALL_SOURCED:-}" ]]; then
CAELESTIA_SKWD_WALL_SOURCED=1

source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/lib/log.sh" 2>/dev/null || true
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/lib/privileges.sh" 2>/dev/null || true
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/lib/packages.sh" 2>/dev/null || true
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/lib/install-fs.sh" 2>/dev/null || true

SKWD_PAPER_PLASMA_REF="v1.0.0-beta.29"
SKWD_PAPER_PLASMA_COMMIT="9c51c4a9c823fbd9534c6f6dd06d0268e14d1338"

skwd_wall_binary_present() {
    command -v skwd-wall-v2 >/dev/null 2>&1 || \
    package_present "skwd-wall-v2" 2>/dev/null || \
    package_present "skwd-wall-v2-bin" 2>/dev/null
}

skwd_paper_plasma_present() {
    package_present "skwd-paper-plasma" 2>/dev/null || \
    [[ -d "${SKWD_PLASMA_DIR:-/usr/share}/plasma/wallpapers/org.skwd.wall.plasma" ]] || \
    [[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/plasma/wallpapers/org.skwd.wall.plasma" ]] || \
    [[ -f "${SKWD_QML_DIR:-/usr/lib/qt6/qml}/org/skwd/wallpaper/libskwdwallpaperplugin.so" ]] || \
    [[ -f "/usr/lib64/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so" ]] || \
    [[ -f "/usr/lib/x86_64-linux-gnu/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so" ]] || \
    [[ -f "/usr/lib/aarch64-linux-gnu/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so" ]] || \
    [[ -f "$HOME/.local/lib/qt6/qml/org/skwd/wallpaper/libskwdwallpaperplugin.so" ]]
}

skwd_wall_present() {
    skwd_wall_binary_present && skwd_paper_plasma_present
}

skwd_drawing_model_present() {
    package_present "skwd-drawing-model" 2>/dev/null || \
    [[ -f "${SKWD_DRAWING_HOME:-/usr/share/skwd-deck/models/drawing}/pack.json" ]]
}

install_skwd_drawing_model_arch() {
    local aur_helper=""
    if command -v yay >/dev/null 2>&1; then
        aur_helper="yay"
    elif command -v paru >/dev/null 2>&1; then
        aur_helper="paru"
    fi
    if [[ -n "$aur_helper" ]] && \
       "$aur_helper" -S --needed --noconfirm skwd-drawing-model >/dev/null 2>&1 && \
       skwd_drawing_model_present; then
        return 0
    fi
    if command -v pacman >/dev/null 2>&1 && \
       caelestia_sudo pacman -S --needed --noconfirm skwd-drawing-model >/dev/null 2>&1 && \
       skwd_drawing_model_present; then
        return 0
    fi
    return 1
}

install_skwd_drawing_model_fedora() {
    if caelestia_sudo dnf install -y skwd-drawing-model >/dev/null 2>&1 && \
       skwd_drawing_model_present; then
        return 0
    fi
    if caelestia_sudo dnf copr enable -y piixini/skwd-wall-v2 >/dev/null 2>&1 && \
       caelestia_sudo dnf install -y skwd-drawing-model >/dev/null 2>&1 && \
       skwd_drawing_model_present; then
        return 0
    fi
    return 1
}

ensure_skwd_drawing_model() {
    if skwd_drawing_model_present; then
        return 0
    fi
    case "${BASE_DISTRO:-unknown}" in
        arch)
            install_skwd_drawing_model_arch
            ;;
        fedora)
            install_skwd_drawing_model_fedora
            ;;
        *)
            return 1
            ;;
    esac
}

enable_skwd_walld_service() {
    if command -v systemctl >/dev/null 2>&1; then
        systemctl --user daemon-reload 2>/dev/null || true
        systemctl --user enable --now skwd-walld.service 2>/dev/null || true
    fi
}

install_skwd_paper_plasma_source() {
    if skwd_paper_plasma_present; then
        return 0
    fi
    info "Installing skwd-paper-plasma plugin from source..."
    local tmp_dir
    tmp_dir="$(mktemp -d)"
    if git clone --depth 1 --branch "$SKWD_PAPER_PLASMA_REF" "https://github.com/liixini/skwd-paper-plasma.git" "$tmp_dir" 2>/dev/null; then
        if [[ "$(git -C "$tmp_dir" rev-parse HEAD)" != "$SKWD_PAPER_PLASMA_COMMIT" ]]; then
            warn "skwd-paper-plasma: $SKWD_PAPER_PLASMA_REF no longer points at $SKWD_PAPER_PLASMA_COMMIT; refusing to build it."
            rm -rf "$tmp_dir"
            return 1
        fi
        if cmake -B "$tmp_dir/build" -S "$tmp_dir" -DCMAKE_INSTALL_PREFIX="$HOME/.local" >/dev/null 2>&1 && \
           cmake --build "$tmp_dir/build" >/dev/null 2>&1 && \
           cmake --install "$tmp_dir/build" >/dev/null 2>&1 && \
           skwd_paper_plasma_present; then
            rm -rf "$tmp_dir"
            return 0
        fi
        if cmake -B "$tmp_dir/build-sys" -S "$tmp_dir" -DCMAKE_INSTALL_PREFIX=/usr >/dev/null 2>&1 && \
           cmake --build "$tmp_dir/build-sys" >/dev/null 2>&1 && \
           install_staged_tree / \
               --allow usr/lib/qt6/qml/org/skwd/wallpaper/ \
               --allow usr/lib64/qt6/qml/org/skwd/wallpaper/ \
               --allow usr/lib/x86_64-linux-gnu/qt6/qml/org/skwd/wallpaper/ \
               --allow usr/lib/aarch64-linux-gnu/qt6/qml/org/skwd/wallpaper/ \
               --allow usr/share/plasma/wallpapers/org.skwd.wall.plasma/ \
               --allow usr/share/licenses/skwd-paper-plasma/ \
               -- cmake --install "$tmp_dir/build-sys" && \
           skwd_paper_plasma_present; then
            rm -rf "$tmp_dir"
            return 0
        fi
    fi
    rm -rf "$tmp_dir"
    return 1
}

install_skwd_wall_arch() {
    info "Installing skwd-wall on Arch (Priority 1: Prebuilt AUR packages)..."
    local aur_helper=""
    if command -v yay >/dev/null 2>&1; then
        aur_helper="yay"
    elif command -v paru >/dev/null 2>&1; then
        aur_helper="paru"
    fi

    if [[ -n "$aur_helper" ]]; then
        if "$aur_helper" -S --needed --noconfirm skwd-wall-v2-bin skwd-lens-bin skwd-paper-plasma 2>/dev/null || \
           "$aur_helper" -S --needed --noconfirm skwd-wall-v2-bin skwd-paper-plasma 2>/dev/null; then
            enable_skwd_walld_service
            if skwd_wall_present; then
                apply_skwd_wall_config
                ok "skwd-wall installed successfully via AUR (prebuilt)."
                return 0
            fi
        fi

        warn "Prebuilt AUR install failed; attempting source AUR packages (Priority 2)..."
        if "$aur_helper" -S --needed --noconfirm skwd-wall-v2 skwd-lens skwd-paper-plasma 2>/dev/null || \
           "$aur_helper" -S --needed --noconfirm skwd-wall-v2 skwd-paper-plasma 2>/dev/null; then
            enable_skwd_walld_service
            if skwd_wall_present; then
                apply_skwd_wall_config
                ok "skwd-wall installed successfully via AUR (source build)."
                return 0
            fi
        fi
    fi

    if caelestia_sudo pacman -S --needed --noconfirm skwd-wall-v2 2>/dev/null; then
        enable_skwd_walld_service
        install_skwd_paper_plasma_source || true
        if skwd_wall_present; then
            apply_skwd_wall_config
            ok "skwd-wall installed successfully via pacman."
            return 0
        fi
    fi

    warn "AUR installation failed or helper unavailable for skwd-wall."
    return 1
}

install_skwd_wall_fedora() {
    info "Installing skwd-wall on Fedora (Priority 1: COPR piixini/skwd-wall-v2)..."

    if command -v rpm-ostree >/dev/null 2>&1; then
        if caelestia_sudo dnf5 copr enable -y piixini/skwd-wall-v2 2>/dev/null || \
           caelestia_sudo dnf copr enable -y piixini/skwd-wall-v2 2>/dev/null; then
            if caelestia_sudo rpm-ostree install --apply-live -y skwd-wall-v2 skwd-deck skwd-paper skwd-lens skwd-lens-model skwd-drawing-model skwd-paper-plasma 2>/dev/null && \
               skwd_wall_present; then
                enable_skwd_walld_service
                apply_skwd_wall_config
                ok "skwd-wall installed successfully via rpm-ostree."
                return 0
            fi
            if caelestia_sudo rpm-ostree install -y skwd-wall-v2 skwd-deck skwd-paper skwd-lens skwd-lens-model skwd-drawing-model skwd-paper-plasma 2>/dev/null; then
                warn "skwd-wall is layered with rpm-ostree and becomes available after a reboot."
                return 3
            fi
        fi
    fi

    if caelestia_sudo dnf copr enable -y piixini/skwd-wall-v2 2>/dev/null; then
        if caelestia_sudo dnf install -y skwd-wall-v2 skwd-lens skwd-drawing-model skwd-paper-plasma 2>/dev/null || \
           (caelestia_sudo dnf install -y skwd-wall-v2 2>/dev/null && caelestia_sudo dnf install -y skwd-paper-plasma 2>/dev/null); then
            enable_skwd_walld_service
            if skwd_wall_present; then
                if ! package_present "skwd-lens" 2>/dev/null; then
                    caelestia_sudo dnf install -y skwd-lens 2>/dev/null || warn "skwd-lens could not be installed."
                fi
                apply_skwd_wall_config
                ok "skwd-wall is installed via dnf (piixini/skwd-wall-v2)."
                return 0
            fi
        fi
    fi

    warn "COPR installation failed for skwd-wall."
    return 1
}

install_skwd_wall_debian() {
    info "skwd-wall has no Debian package upstream; the built-in wallpaper engine will be used."
    return 2
}

apply_skwd_wall_config() {
    local repo_root="${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
    local export_script=""
    local candidate
    for candidate in \
        "$repo_root/shell/scripts/export-plasma-config.sh" \
        "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/caelestia/scripts/export-plasma-config.sh" \
        "/etc/xdg/quickshell/caelestia/scripts/export-plasma-config.sh"; do
        if [[ -x "$candidate" ]]; then
            export_script="$candidate"
            break
        fi
    done
    if [[ -n "$export_script" ]]; then
        info "Applying skwd-wall configuration..."
        "$export_script" skwd 2>/dev/null || true
    fi
}

finish_skwd_wall_setup() {
    enable_skwd_walld_service
    apply_skwd_wall_config
    if ! ensure_skwd_drawing_model; then
        warn "skwd drawing model pack is unavailable; Drawing transitions stay disabled."
    fi
}

ensure_skwd_wall() {
    if skwd_wall_present; then
        finish_skwd_wall_setup
        ok "skwd-wall (picker + Plasma integration + daemon) is installed."
        return 0
    fi

    local status=1
    case "${BASE_DISTRO:-unknown}" in
        fedora)
            status=0
            install_skwd_wall_fedora || status=$?
            ;;
        arch)
            status=0
            install_skwd_wall_arch || status=$?
            ;;
        debian)
            status=0
            install_skwd_wall_debian || status=$?
            ;;
        *)
            status=0
            install_skwd_wall_arch || status=$?
            if [[ "$status" -ne 0 && "$status" -ne 3 ]]; then
                status=0
                install_skwd_wall_fedora || status=$?
            fi
            ;;
    esac

    if [[ "$status" -eq 3 ]]; then
        warn "skwd-wall is layered with rpm-ostree; reboot to finish the installation."
        return 3
    fi
    if [[ "$status" -eq 2 ]]; then
        warn "skwd-wall is not available on this distribution; using the built-in wallpaper engine."
        return 2
    fi

    if [[ "$status" -eq 0 ]] && skwd_wall_present; then
        finish_skwd_wall_setup
        return 0
    fi

    warn "skwd-wall is not installed."
    record_failed_package "skwd-wall" 2>/dev/null || true
    return 1
}

fi
