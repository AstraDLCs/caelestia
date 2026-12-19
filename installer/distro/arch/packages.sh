#!/usr/bin/env bash

set -uo pipefail

if [[ -n "${BUNDLE_DIR:-}" ]]; then
    source "$BUNDLE_DIR/scripts/lib/privileges.sh"
else
    __caelestia_script_dir="${BASH_SOURCE[0]%/*}"
    [[ "$__caelestia_script_dir" != "${BASH_SOURCE[0]}" ]] || __caelestia_script_dir="."
    source "$__caelestia_script_dir/../../../scripts/lib/privileges.sh"
    unset __caelestia_script_dir
fi
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/log.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/toolchain.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/packages.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/darkly.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/install-fs.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/skwd-wall.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/plasma-audio-visualizer.sh"

info "Installing Arch packages..."

APP2UNIT_REF="v1.5.3"
APP2UNIT_COMMIT="78519f3ab22bee2721e25a11e25f5c3b71be1fd9"
TTF_RUBIK_VF_COMMIT="e337a5f69a9bea30e58d05bd40184d79cc099628"

DEFAULT_SHELL="${DEFAULT_SHELL:-zsh}"
if [[ -z "${INSTALL_FISH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "fish" ]]; then INSTALL_FISH=true; else INSTALL_FISH=false; fi
fi
if [[ -z "${INSTALL_ZSH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "zsh" ]]; then INSTALL_ZSH=true; else INSTALL_ZSH=false; fi
fi
INSTALL_PAPIRUS="${INSTALL_PAPIRUS:-true}"
INSTALL_DARKLY="${INSTALL_DARKLY:-true}"

build_and_install_aur_package() {
    local dir="$1" package_file
    if ! ( cd "$dir" || exit 1; makepkg --noconfirm ); then
        return 1
    fi
    package_file="$(find "$dir" -maxdepth 1 -type f -name '*.pkg.tar.*' -print -quit 2>/dev/null)"
    [[ -n "$package_file" ]] || return 1
    caelestia_sudo pacman -U --noconfirm "$package_file"
}

if ! command -v yay >/dev/null 2>&1; then
    info "yay not found - installing..."
    caelestia_sudo pacman -S --needed --noconfirm base-devel git || true
    tmpdir="$(mktemp -d)"
    if git clone --depth 1 -- https://aur.archlinux.org/yay-bin.git "$tmpdir"; then
        build_and_install_aur_package "$tmpdir"
    fi
    rm -rf "$tmpdir"
fi

PACKAGE_GROUP="${PACKAGE_GROUP:-all}"

CORE_PACKAGES=(
    cmake ninja ccache qt6-tools extra-cmake-modules gcc-libs glibc rsync
    vulkan-headers

    wl-clipboard cliphist wl-clip-persist app2unit wireplumber jq

    aubio lm_sensors libpipewire pulseaudio-qt libpulse fftw

    qt6-base qt6-declarative qt6-wayland qt6-shadertools qt6-svg
    qt6-multimedia qt6-5compat qt6-imageformats

    kglobalaccel kglobalacceld kguiaddons kwindowsystem
    kcoreaddons kconfig networkmanager-qt kpipewire kwin

    krunner baloo

    ffmpeg libqalculate libsecret ksshaskpass libx11

    protobuf openssl avahi icu
)

SHELL_PACKAGES=(
    quickshell matugen python
    skwd-wall-v2-bin skwd-lens-bin skwd-drawing-model skwd-paper-plasma
    plasma6-applets-audio-visualizer
    konsole eza fastfetch starship btop bash
    pciutils
)

THEME_PACKAGES=(
    adw-gtk-theme ttf-jetbrains-mono-nerd ttf-material-symbols-variable
    ttf-rubik-vf ttf-cascadia-code-nerd noto-fonts noto-fonts-cjk noto-fonts-emoji
)

UTILITY_PACKAGES=(
    swappy networkmanager imagemagick tesseract tesseract-data-eng
    spectacle gpu-screen-recorder power-profiles-daemon
    xdg-utils sassc lazygit xdg-user-dirs
    print-manager plasma-keyboard
)

PACKAGES=()
case "$PACKAGE_GROUP" in
    core)   PACKAGES=("${CORE_PACKAGES[@]}") ;;
    shell)  PACKAGES=("${SHELL_PACKAGES[@]}") ;;
    themes) PACKAGES=("${THEME_PACKAGES[@]}") ;;
    utils)  PACKAGES=("${UTILITY_PACKAGES[@]}") ;;
    all|*)  PACKAGES=("${CORE_PACKAGES[@]}" "${SHELL_PACKAGES[@]}" "${THEME_PACKAGES[@]}" "${UTILITY_PACKAGES[@]}") ;;
esac

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "shell" ]]; then
    if [[ "$INSTALL_ZSH" == "true" ]]; then
        PACKAGES+=(zsh)
    else
        info "Skipping Zsh installation by user choice."
    fi
    if [[ "$INSTALL_FISH" == "true" ]]; then
        PACKAGES+=(fish)
    else
        info "Skipping Fish installation by user choice."
    fi
fi

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "themes" ]]; then
    if [[ "$INSTALL_PAPIRUS" == "true" ]]; then
        PACKAGES+=(papirus-icon-theme)
    else
        info "Skipping Papirus icon theme installation by user choice."
    fi
fi

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "core" ]]; then
    if cava_sdk_installed || install_cava_sdk arch; then
        info "CAVA SDK ready."
    else
        PACKAGES+=(libcava)
    fi
fi
if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "themes" ]]; then
    if [[ "$INSTALL_DARKLY" == "true" ]]; then
        PACKAGES+=(darkly-bin)
    else
        info "Skipping Darkly package installation by user choice."
    fi
fi

if grep -q '^\[caelestia-bin\]' /etc/pacman.conf 2>/dev/null; then
    info "Removing stale caelestia-bin repo entry from pacman.conf..."
    caelestia_sudo sed -i '/^\[caelestia-bin\]/,/^$/d' /etc/pacman.conf
fi

info "Installing packages (group: $PACKAGE_GROUP)..."
FAILED_PKGS=()

SOURCE_BUILD_REPOS=(
    "ttf-rubik-vf        https://github.com/googlefonts/rubik"
    "app2unit            https://github.com/Vladimir-csp/app2unit"
)

source_repo_for() {
    local name="$1" entry pkg url
    for entry in "${SOURCE_BUILD_REPOS[@]}"; do
        read -r pkg url <<<"$entry"
        if [[ "$pkg" == "$name" ]]; then
            echo "$url"
            return 0
        fi
    done
    echo ""
    return 1
}

clone_pinned_source() {
    local pkg="$1" repo="$2" tmpdir="$3"
    case "$pkg" in
        app2unit)
            git clone --depth 1 --branch "$APP2UNIT_REF" "$repo" "$tmpdir" 2>/dev/null || return 1
            [[ "$(git -C "$tmpdir" rev-parse HEAD 2>/dev/null)" == "$APP2UNIT_COMMIT" ]] || return 1
            ;;
        ttf-rubik-vf)
            git -C "$tmpdir" init -q || return 1
            git -C "$tmpdir" remote add origin "$repo" || return 1
            git -C "$tmpdir" fetch --depth 1 origin "$TTF_RUBIK_VF_COMMIT" 2>/dev/null || return 1
            git -C "$tmpdir" checkout -q FETCH_HEAD || return 1
            [[ "$(git -C "$tmpdir" rev-parse HEAD 2>/dev/null)" == "$TTF_RUBIK_VF_COMMIT" ]] || return 1
            ;;
        *)
            return 1
            ;;
    esac
}

build_from_source() {
    local pkg="$1" repo="$2" tmpdir
    local -a allow=()
    case "$pkg" in
        app2unit)
            allow=(
                --allow usr/local/bin/app2unit
                --allow usr/local/bin/app2unit-open
                --allow usr/local/bin/app2unit-open-scope
                --allow usr/local/bin/app2unit-open-service
                --allow usr/local/bin/app2unit-term
                --allow usr/local/bin/app2unit-term-scope
                --allow usr/local/bin/app2unit-term-service
                --allow usr/local/share/man/man1/app2unit.1.gz
            )
            ;;
        ttf-rubik-vf)
            allow=(--allow usr/share/fonts/ --allow usr/local/share/fonts/)
            ;;
    esac
    tmpdir="$(mktemp -d)"
    if ! clone_pinned_source "$pkg" "$repo" "$tmpdir"; then
        err "$pkg: refusing to build a clone that is not the pinned commit."
        rm -rf "$tmpdir"
        return 1
    fi
    (
        cd "$tmpdir" || exit 1
        if [ -f "meson.build" ]; then
            meson setup build && meson compile -C build && install_staged_tree / "${allow[@]}" -- meson install -C build
        elif [ -f "CMakeLists.txt" ]; then
            cmake -B build && cmake --build build && install_staged_tree / "${allow[@]}" -- cmake --install build
        elif [ -x "autogen.sh" ] || [ -f "configure.ac" ] || [ -f "configure" ]; then
            if [ -x "autogen.sh" ]; then ./autogen.sh; fi
            ./configure && make && install_staged_tree / "${allow[@]}" -- make install
        elif [ -f "Makefile" ] || [ -f "makefile" ] || [ -f "GNUmakefile" ]; then
            make && install_staged_tree / "${allow[@]}" -- make install
        else
            err "No recognized build system for $pkg; skipping source build."
            exit 1
        fi
    ) || {
        err "Manual build for $pkg failed."
        rm -rf "$tmpdir"
        return 1
    }
    rm -rf "$tmpdir"
    return 0
}

mapfile -t MISSING_PKGS < <(filter_missing "${PACKAGES[@]}")

if (( ${#MISSING_PKGS[@]} > 0 )); then
    if ! yay -S --needed --noconfirm "${MISSING_PKGS[@]}"; then
        info "Batch install had failures. Retrying individually..."
        for pkg in "${MISSING_PKGS[@]}"; do
            if package_present "$pkg"; then
                continue
            fi
            if ! yay -S --needed --noconfirm "$pkg"; then
                info "yay failed to install $pkg. Attempting manual build from AUR..."
                _built=no
                tmpdir="$(mktemp -d)"
                if git clone --depth 1 -- "https://aur.archlinux.org/${pkg}.git" "$tmpdir"; then
                    build_and_install_aur_package "$tmpdir" && _built=yes || {
                        err "Manual build from AUR for $pkg failed."
                    }
                else
                    err "Could not fetch AUR repository for $pkg."
                fi
                rm -rf "$tmpdir"

                if [[ "$_built" != "yes" ]]; then
                    repo="$(source_repo_for "$pkg")"
                    if [[ -n "$repo" ]]; then
                        info "Compiling $pkg from source ($repo)..."
                        if build_from_source "$pkg" "$repo"; then
                            info "Built $pkg from source."
                        else
                            FAILED_PKGS+=("$pkg")
                        fi
                    else
                        err "No source repository mapping for $pkg."
                        FAILED_PKGS+=("$pkg")
                    fi
                fi
            fi
        done
    fi
else
    info "All requested packages for group $PACKAGE_GROUP are already installed."
fi

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "themes" ]]; then
    if [[ "$INSTALL_DARKLY" == "true" ]]; then
        if ! darkly_gtk_installed; then
            info "Installing Darkly GTK theme..."
            yay -S --needed --noconfirm sassc >/dev/null 2>&1 || caelestia_sudo pacman -S --needed --noconfirm sassc >/dev/null 2>&1 || true
            install_darkly_gtk_theme || FAILED_PKGS+=("darkly-gtk")
        fi
    else
        info "Skipping Darkly GTK theme by user choice."
    fi
fi

if command -v xdg-user-dirs-update >/dev/null 2>&1; then
    xdg-user-dirs-update || true
fi

if command -v sassc >/dev/null 2>&1 && ! command -v sass >/dev/null 2>&1; then
    caelestia_sudo ln -sf /usr/bin/sassc /usr/local/bin/sass || true
fi

if [ ${#FAILED_PKGS[@]} -ne 0 ]; then
    mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde"
    err "The following packages could not be installed:"
    for pkg in "${FAILED_PKGS[@]}"; do
        err "  - $pkg"
        echo "$pkg" >> "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/failed_packages.txt"
    done
fi

info "Arch package installation complete."
