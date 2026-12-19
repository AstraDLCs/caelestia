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
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/matugen.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/skwd-wall.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/plasma-audio-visualizer.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/fonts.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/install-fs.sh"
source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}/scripts/lib/download.sh"

DARKLY_VERSION="0.5.43"

darkly_rpm_asset_url() {
    local release_json ver asset curl jq
    curl="$(system_tool curl)"
    jq="$(system_tool jq)"
    [[ -n "$curl" && -n "$jq" ]] || return 1
    release_json="$("$curl" -fsSL "https://api.github.com/repos/Bali10050/Darkly/releases/tags/v${DARKLY_VERSION}" 2>/dev/null || true)"
    [[ -n "$release_json" ]] || return 1
    ver="$(rpm -E %fedora 2>/dev/null | tr -d '[:space:]')"
    if [[ -n "$ver" ]]; then
        asset="$(printf '%s' "$release_json" | "$jq" -r --arg needle ".fc${ver}.x86_64.rpm" '
            first(.assets[]
                | select((.browser_download_url // "") | test("\\.rpm$") and contains($needle)))
            | "\(.browser_download_url // "")\t\(.digest // "")"
        ' 2>/dev/null)"
        [[ -n "$asset" && "$asset" != $'\t' ]] && { printf '%s\n' "$asset"; return 0; }
    fi
    asset="$(printf '%s' "$release_json" | "$jq" -r '
        first(.assets[] | select((.browser_download_url // "") | test("\\.fc[0-9]+\\.x86_64\\.rpm$")))
        | "\(.browser_download_url // "")\t\(.digest // "")"
    ' 2>/dev/null)"
    [[ -n "$asset" && "$asset" != $'\t' ]] && { printf '%s\n' "$asset"; return 0; }
    return 1
}

info "Installing Fedora packages..."

DEFAULT_SHELL="${DEFAULT_SHELL:-zsh}"
if [[ -z "${INSTALL_FISH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "fish" ]]; then INSTALL_FISH=true; else INSTALL_FISH=false; fi
fi
if [[ -z "${INSTALL_ZSH+x}" ]]; then
    if [[ "$DEFAULT_SHELL" == "zsh" ]]; then INSTALL_ZSH=true; else INSTALL_ZSH=false; fi
fi
INSTALL_PAPIRUS="${INSTALL_PAPIRUS:-true}"
INSTALL_DARKLY="${INSTALL_DARKLY:-true}"

PACKAGE_GROUP="${PACKAGE_GROUP:-all}"

GPU_SCREEN_RECORDER_REF="6.1.3"
GPU_SCREEN_RECORDER_COMMIT="396526a908f8f1b9cb826a9187a2c9150f44d94d"

APP2UNIT_REF="v1.4.4"
APP2UNIT_COMMIT="47e23ec6ab9e97bbe335c32fb640744a29bf32f7"

NERD_FONTS_VERSION="3.0.2"
CASCADIA_CODE_SHA256="e68cf12cc3c14a18b9ddce0e77f66a78e3ebec4a5224423674fdd9303c5c9272"
JETBRAINS_MONO_SHA256="1fa397478bfca4917dba796eeeb5a428c0834e760b1d96caffff633d6238fdce"

CORE_PACKAGES=(
    cmake ninja-build ccache qt6-qttools-devel extra-cmake-modules libgcc glibc

    wl-clipboard cliphist wl-clip-persist wireplumber jq

    aubio aubio-devel lm_sensors lm_sensors-devel pipewire-devel
    pulseaudio-qt-qt6-devel pulseaudio-libs-devel fftw-devel

    qt6-qtbase qt6-qtbase-private-devel qt6-qtdeclarative qt6-qtdeclarative-devel
    qt6-qtwayland qt6-qtwayland-devel qt6-qtsvg qt6-qtsvg-devel qt6-qtshadertools-devel
    qt6-qtmultimedia-devel qt6-qt5compat-devel qt6-qtimageformats

    kf6-kglobalaccel-devel kf6-kwindowsystem-devel kf6-kguiaddons-devel
    kf6-kcoreaddons-devel kwin-devel kf6-kconfig-devel
    kf6-networkmanager-qt-devel kpipewire kpipewire-devel
    kf6-kcmutils-devel kf6-kconfigwidgets-devel kf6-ki18n-devel wayland-devel
    libepoxy-devel libdrm-devel

    kf6-krunner-devel kf6-baloo

    libqalculate libqalculate-devel libsecret ksshaskpass libX11-devel

    protobuf-devel protobuf-compiler openssl-devel avahi libicu-devel
)

SHELL_PACKAGES=(
    konsole eza fastfetch starship btop bash
    pciutils
)

THEME_PACKAGES=(
    adw-gtk3-theme google-rubik-fonts google-noto-sans-fonts
    google-noto-sans-cjk-ttc-fonts google-noto-emoji-fonts
)

UTILITY_PACKAGES=(
    swappy NetworkManager ImageMagick
    tesseract tesseract-langpack-eng spectacle gpu-screen-recorder
    power-profiles-daemon
    xdg-utils sassc xdg-user-dirs
    plasma-print-manager plasma-keyboard
)

COPR_CORE=(app2unit libcava)
COPR_SHELL=(quickshell-git matugen skwd-wall-v2 skwd-lens skwd-drawing-model skwd-paper-plasma plasma-audio-visualizer)
COPR_UTILS=(gpu-screen-recorder)

PACKAGES=()
COPR_PKGS=()
case "$PACKAGE_GROUP" in
    core)   PACKAGES=("${CORE_PACKAGES[@]}");   COPR_PKGS=("${COPR_CORE[@]}") ;;
    shell)  PACKAGES=("${SHELL_PACKAGES[@]}");  COPR_PKGS=("${COPR_SHELL[@]}") ;;
    themes) PACKAGES=("${THEME_PACKAGES[@]}");  COPR_PKGS=() ;;
    utils)  PACKAGES=("${UTILITY_PACKAGES[@]}"); COPR_PKGS=("${COPR_UTILS[@]}") ;;
    all|*)  PACKAGES=("${CORE_PACKAGES[@]}" "${SHELL_PACKAGES[@]}" "${THEME_PACKAGES[@]}" "${UTILITY_PACKAGES[@]}")
            COPR_PKGS=("${COPR_CORE[@]}" "${COPR_SHELL[@]}" "${COPR_UTILS[@]}" "starship" "wl-clip-persist") ;;
esac

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "core" ]]; then
    PACKAGES+=("${COPR_CORE[@]}")
fi
if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "shell" ]]; then
    PACKAGES+=("${COPR_SHELL[@]}")
fi

info "Installing packages (group: $PACKAGE_GROUP)..."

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

if ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
    info "Enabling RPM Fusion for H264 hardware codecs..."
    caelestia_sudo dnf install -y "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm" "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm" || true
    caelestia_sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing || true
fi

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "core" ]]; then
    PACKAGES+=(ffmpeg)
fi

BATCH_PKGS=()
for pkg in "${PACKAGES[@]}"; do
    _is_copr="no"
    for cp in "${COPR_PKGS[@]}"; do
        if [[ "$pkg" == "$cp" ]]; then _is_copr="yes"; break; fi
    done
    if [[ "$_is_copr" == "no" ]]; then
        BATCH_PKGS+=("$pkg")
    fi
done

FAILED_PKGS=()

mapfile -t MISSING_PKGS < <(filter_missing "${BATCH_PKGS[@]}")

if (( ${#MISSING_PKGS[@]} > 0 )); then
    info "Installing packages via dnf (batch mode)..."
    if ! caelestia_sudo dnf install -y "${MISSING_PKGS[@]}"; then
        info "Batch install had failures. Retrying standard packages individually..."
        for pkg in "${MISSING_PKGS[@]}"; do
            if ! package_present "$pkg"; then
                if ! caelestia_sudo dnf install -y "$pkg"; then
                    err "dnf failed to install $pkg."
                    FAILED_PKGS+=("$pkg")
                fi
            fi
        done
    fi
else
    info "All standard packages for group $PACKAGE_GROUP are already installed."
fi

for pkg in "${COPR_PKGS[@]}"; do
    _needed="no"
    for op in "${PACKAGES[@]}"; do
        if [[ "$op" == "$pkg" ]]; then _needed="yes"; break; fi
    done
    if [[ "$_needed" == "no" ]]; then continue; fi

    if [[ "$pkg" == "matugen" ]]; then
        if package_present matugen; then
            cleanup_legacy_cargo_matugen
            continue
        fi
    elif package_present "$pkg" || command -v "$pkg" >/dev/null 2>&1; then
        continue
    fi

    if [[ "$pkg" == "libcava" ]] && cava_sdk_installed; then
        continue
    fi

    if caelestia_sudo dnf install -y "$pkg" 2>/dev/null; then
        if [[ "$pkg" == "matugen" ]] && package_present matugen; then
            cleanup_legacy_cargo_matugen
        fi
        continue
    fi

    info "dnf failed to install $pkg. Attempting copr fallback..."
    COPR_FAILED="yes"
    case "$pkg" in
        quickshell-git|quickshell)
            if caelestia_sudo dnf copr enable -y errornointernet/quickshell && caelestia_sudo dnf install -y quickshell-git; then
                COPR_FAILED="no"
            fi
            ;;
        matugen)
            if install_matugen_fedora; then
                COPR_FAILED="no"
            fi
            ;;
        skwd-wall-v2|skwd-wall|skwd-lens|skwd-drawing-model|skwd-paper-plasma)
            if install_skwd_wall_fedora; then
                COPR_FAILED="no"
            fi
            ;;
        plasma-audio-visualizer)
            if install_plasma_audio_visualizer_fedora; then
                COPR_FAILED="no"
            fi
            ;;
        gpu-screen-recorder)
            if caelestia_sudo dnf copr enable -y brycensranch/gpu-screen-recorder-git && caelestia_sudo dnf install -y gpu-screen-recorder; then
                COPR_FAILED="no"
            fi
            ;;
        app2unit)
            if caelestia_sudo dnf copr enable -y celestelove/app2unit && caelestia_sudo dnf install -y app2unit; then
                COPR_FAILED="no"
            fi
            ;;
        starship)
            if caelestia_sudo dnf copr enable -y atim/starship && caelestia_sudo dnf install -y starship; then
                COPR_FAILED="no"
            fi
            ;;
        libcava)
            if cava_sdk_installed || install_cava_sdk fedora; then
                info "CAVA SDK ready."
                COPR_FAILED="no"
            elif caelestia_sudo dnf copr enable -y celestelove/libcava && caelestia_sudo dnf install -y libcava-devel; then
                COPR_FAILED="no"
            fi
            ;;
        wl-clip-persist)
            if caelestia_sudo dnf copr enable -y leloubil/wl-clip-persist && caelestia_sudo dnf install -y wl-clip-persist; then
                COPR_FAILED="no"
            fi
            ;;
    esac

    if [ "$COPR_FAILED" = "no" ]; then
        continue
    fi

    info "Copr fallback failed or not defined for $pkg. Attempting manual build..."
    case "$pkg" in
        app2unit)
            tmpdir="$(mktemp -d)"
            caelestia_sudo dnf install -y make
            if git clone --depth 1 --branch "$APP2UNIT_REF" https://github.com/Vladimir-csp/app2unit "$tmpdir"; then
                if [[ "$(git -C "$tmpdir" rev-parse HEAD)" != "$APP2UNIT_COMMIT" ]]; then
                    err "$pkg: $APP2UNIT_REF no longer points at $APP2UNIT_COMMIT; refusing to build it."
                    FAILED_PKGS+=("$pkg")
                else
                    (
                        cd "$tmpdir" || exit 1
                        install_staged_tree / \
                            --allow usr/local/bin/app2unit \
                            --allow usr/local/bin/app2unit-open \
                            --allow usr/local/bin/app2unit-open-scope \
                            --allow usr/local/bin/app2unit-open-service \
                            --allow usr/local/bin/app2unit-term \
                            --allow usr/local/bin/app2unit-term-scope \
                            --allow usr/local/bin/app2unit-term-service \
                            --allow usr/local/share/man/man1/app2unit.1.gz \
                            -- make install
                    ) || { err "Manual build for $pkg failed."; FAILED_PKGS+=("$pkg"); }
                fi
            else
                err "Failed to clone $pkg."
                FAILED_PKGS+=("$pkg")
            fi
            rm -rf "$tmpdir"
            ;;
        gpu-screen-recorder)
            tmpdir="$(mktemp -d)"
            caelestia_sudo dnf install -y meson ninja-build pkgconf libXcomposite-devel libXrandr-devel libXfixes-devel libdrm-devel wayland-devel pipewire-devel libcap-devel ffmpeg-devel
            info "Building gpu-screen-recorder $GPU_SCREEN_RECORDER_REF from repo.dec05eba.com (pinned ref)."
            if git clone --depth 1 --branch "$GPU_SCREEN_RECORDER_REF" https://repo.dec05eba.com/gpu-screen-recorder "$tmpdir"; then
                if [[ "$(git -C "$tmpdir" rev-parse HEAD)" != "$GPU_SCREEN_RECORDER_COMMIT" ]]; then
                    err "$pkg: $GPU_SCREEN_RECORDER_REF no longer points at $GPU_SCREEN_RECORDER_COMMIT; refusing to build it."
                    FAILED_PKGS+=("$pkg")
                else
                    (
                        cd "$tmpdir" || exit 1
                        meson setup build -Dcapabilities=false -Dsystemd=false -Dnvidia_suspend_fix=false &&
                            ninja -C build &&
                            install_staged_tree / \
                                --allow usr/local/bin/gsr-kms-server \
                                --allow usr/local/bin/gsr-cli \
                                --allow usr/local/bin/gpu-screen-recorder \
                                --allow usr/local/include/gsr/plugin.h \
                                --allow usr/local/share/man/man1/gpu-screen-recorder.1 \
                                --allow usr/local/share/man/man1/gsr-cli.1 \
                                --allow usr/local/share/man/man1/gsr-kms-server.1 \
                                --allow usr/local/share/gpu-screen-recorder/ \
                                -- meson install -C build
                    ) || { err "Manual build for $pkg failed."; FAILED_PKGS+=("$pkg"); }
                fi
            else
                err "Failed to clone $pkg."
                FAILED_PKGS+=("$pkg")
            fi
            rm -rf "$tmpdir"
            ;;
        starship)
            _installer="$(mktemp)"
            if fetch_asset https://starship.rs/install.sh "$_installer" 2>/dev/null; then
                info "starship installer SHA-256: $(file_sha256 "$_installer")"
                if sh -s -- -y < "$_installer"; then
                    info "starship installed successfully."
                else
                    err "Failed to install starship; install it yourself with the script from https://starship.rs/install.sh and re-run the installer."
                    FAILED_PKGS+=("$pkg")
                fi
            else
                err "Could not download the starship installer; install it yourself from https://starship.rs/install.sh and re-run the installer."
                FAILED_PKGS+=("$pkg")
            fi
            rm -f "$_installer"
            ;;
        *)
            err "No manual fallback defined for $pkg."
            FAILED_PKGS+=("$pkg")
            ;;
    esac
done

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "themes" ]]; then

info "Downloading and installing required custom fonts (parallel)..."
font_dir="$(user_font_dir)"
mkdir -p "$font_dir"
font_tmp="$(mktemp -d)"

fetch_asset "https://github.com/google/material-design-icons/raw/master/variablefont/MaterialSymbolsRounded%5BFILL%2CGRAD%2Copsz%2Cwght%5D.ttf" "$font_tmp/MaterialSymbolsRounded.ttf" &
_pid_ms=$!

fetch_asset "https://github.com/ryanoasis/nerd-fonts/releases/download/v${NERD_FONTS_VERSION}/CascadiaCode.zip" "$font_tmp/CascadiaCode.zip" &
_pid_cc=$!

fetch_asset "https://github.com/ryanoasis/nerd-fonts/releases/download/v${NERD_FONTS_VERSION}/JetBrainsMono.zip" "$font_tmp/JetBrainsMono.zip" &
_pid_jb=$!

_ms_status=0
_cc_status=0
_jb_status=0
wait "$_pid_ms" || _ms_status=$?
wait "$_pid_cc" || _cc_status=$?
wait "$_pid_jb" || _jb_status=$?

if [[ "$_ms_status" -ne 0 ]]; then
    err "Failed to download Material Symbols font."
    FAILED_PKGS+=("Material Symbols font")
elif ! install_checked_font "$font_tmp/MaterialSymbolsRounded.ttf" MaterialSymbolsRounded.ttf; then
    FAILED_PKGS+=("Material Symbols font")
fi

if [[ "$_cc_status" -ne 0 ]]; then
    err "Failed to download CascadiaCode font."
    FAILED_PKGS+=("CascadiaCode font")
elif ! nerd_font_archive_matches "$font_tmp/CascadiaCode.zip" "$CASCADIA_CODE_SHA256" "CascadiaCode.zip"; then
    FAILED_PKGS+=("CascadiaCode font")
elif ! unzip -qo "$font_tmp/CascadiaCode.zip" -d "$font_dir" 2>/dev/null; then
    err "Failed to extract CascadiaCode font."
    FAILED_PKGS+=("CascadiaCode font")
fi

if [[ "$_jb_status" -ne 0 ]]; then
    err "Failed to download JetBrains Mono Nerd Font."
    FAILED_PKGS+=("JetBrains Mono Nerd Font")
elif ! nerd_font_archive_matches "$font_tmp/JetBrainsMono.zip" "$JETBRAINS_MONO_SHA256" "JetBrainsMono.zip"; then
    FAILED_PKGS+=("JetBrains Mono Nerd Font")
elif ! unzip -qo "$font_tmp/JetBrainsMono.zip" -d "$font_dir" 2>/dev/null; then
    err "Failed to extract JetBrains Mono Nerd Font."
    FAILED_PKGS+=("JetBrains Mono Nerd Font")
fi
rm -rf "$font_tmp"

fc-cache -f

mirror_login_fonts || FAILED_PKGS+=("Login screen fonts")

info "Installing Darkly KDE Theme from COPR..."
if [[ "$INSTALL_DARKLY" == "true" ]]; then
    if ! command -v darkly >/dev/null 2>&1 && ! package_present darkly; then
        if ! caelestia_sudo dnf install -y darkly 2>/dev/null; then
            info "Enabling Darkly COPR (deltacopy/darkly)..."
            if ! (caelestia_sudo dnf copr enable -y deltacopy/darkly && caelestia_sudo dnf install -y darkly); then
                info "COPR install failed; falling back to prebuilt RPM from GitHub releases..."
                _darkly_dir="$(mktemp -d)" || _darkly_dir=""
                if [[ -n "$_darkly_dir" ]] && fetch_darkly_package darkly_rpm_asset_url rpm "$_darkly_dir"; then
                    if ! caelestia_sudo dnf install -y "$_darkly_dir/darkly.rpm"; then
                        err "Failed to install Darkly RPM."
                        FAILED_PKGS+=("darkly")
                    fi
                else
                    err "No usable prebuilt Darkly RPM for this Fedora version."
                    FAILED_PKGS+=("darkly")
                fi
                if [[ -n "$_darkly_dir" ]]; then
                    rm -rf "$_darkly_dir"
                fi
            fi
        fi
    fi

    if ! darkly_gtk_installed; then
        info "Installing Darkly GTK theme..."
        caelestia_sudo dnf install -y sassc || true
        install_darkly_gtk_theme || FAILED_PKGS+=("darkly-gtk")
    fi
else
    info "Skipping Darkly package installation by user choice."
fi

fi

if command -v xdg-user-dirs-update >/dev/null 2>&1; then
    xdg-user-dirs-update || true
fi

if [[ "$PACKAGE_GROUP" == "all" || "$PACKAGE_GROUP" == "shell" ]]; then

if command -v sassc >/dev/null 2>&1 && ! command -v sass >/dev/null 2>&1; then
    caelestia_sudo ln -sf /usr/bin/sassc /usr/local/bin/sass || true
fi

if ! command -v qdbus6 >/dev/null 2>&1; then
    _qdbus_qt6="$(command -v qdbus-qt6 2>/dev/null || true)"
    case "$_qdbus_qt6" in
        /usr/bin/*|/usr/lib/*|/usr/lib64/*)
            caelestia_sudo ln -sf "$_qdbus_qt6" /usr/local/bin/qdbus6 || true
            ;;
        *)
            if [[ -x "/usr/lib64/qt6/bin/qdbus" ]]; then
                caelestia_sudo ln -sf /usr/lib64/qt6/bin/qdbus /usr/local/bin/qdbus6 || true
            elif [[ -x "/usr/lib/qt6/bin/qdbus" ]]; then
                caelestia_sudo ln -sf /usr/lib/qt6/bin/qdbus /usr/local/bin/qdbus6 || true
            fi
            ;;
    esac
fi

fi

if [ ${#FAILED_PKGS[@]} -ne 0 ]; then
    mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde"
    err "The following packages could not be installed:"
    for pkg in "${FAILED_PKGS[@]}"; do
        err "  - $pkg"
        echo "$pkg" >> "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/failed_packages.txt"
    done
fi

info "Fedora package installation complete."
