#!/usr/bin/env bash
if [[ -z "${CAELESTIA_KWIN_EFFECT_SOURCED:-}" ]]; then
CAELESTIA_KWIN_EFFECT_SOURCED=1

source "$(dirname "${BASH_SOURCE[0]}")/kwin-paths.sh"

kwin_plugin_version() {
    local ver=""
    if [[ -f /usr/include/kwin/config-kwin.h ]]; then
        ver="$(grep -oE 'KWIN_PLUGIN_VERSION_STRING "[^"]+"' /usr/include/kwin/config-kwin.h 2>/dev/null | cut -d'"' -f2 || true)"
    fi
    if [[ -z "$ver" ]] && command -v kwin_wayland >/dev/null 2>&1; then
        ver="$(kwin_wayland --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
    fi
    printf '%s\n' "${ver:-unknown}"
}

kwin_effect_plugin_version() {
    local so="$1"
    grep -aoE 'org\.kde\.kwin\.EffectPluginFactory[0-9]+\.[0-9]+\.[0-9]+' "$so" 2>/dev/null | head -n1 | sed 's/org\.kde\.kwin\.EffectPluginFactory//' || true
}

kwin_effect_built_file() {
    local build_dir="$1" filename="$2" built
    shopt -s nullglob globstar
    for built in "$build_dir"/**/"$filename"; do
        shopt -u nullglob globstar
        printf '%s\n' "$built"
        return 0
    done
    shopt -u nullglob globstar
    return 1
}

kwin_effect_installed_file() {
    kwin_find_installed_file "kwin/effects/plugins/$1"
}

kwin_effect_signature() {
    local extra="$1" built="$2" installed="$3"
    printf '%s %s %s %s\n' \
        "$(kwin_plugin_version)" \
        "$extra" \
        "$(file_sha256 "$built")" \
        "$(stat -c '%s:%Y' "$installed" 2>/dev/null || echo missing)"
}

kwin_effect_up_to_date() {
    local stamp="$1" build_dir="$2" filename="$3" extra="${4:-}"
    local built installed kwin_ver
    built="$(kwin_effect_built_file "$build_dir" "$filename")" || return 1
    installed="$(kwin_effect_installed_file "$filename")" || return 1
    kwin_ver="$(kwin_plugin_version)"
    if [[ -n "$kwin_ver" && "$kwin_ver" != "unknown" ]]; then
        [[ "$(kwin_effect_plugin_version "$installed")" == "$kwin_ver" ]] || return 1
        [[ "$(kwin_effect_plugin_version "$built")" == "$kwin_ver" ]] || return 1
    fi
    [[ -f "$stamp" ]] || return 1
    [[ "$(cat "$stamp")" == "$(kwin_effect_signature "$extra" "$built" "$installed")" ]]
}

kwin_effect_record_install() {
    local stamp="$1" build_dir="$2" filename="$3" extra="${4:-}"
    local built installed
    built="$(kwin_effect_built_file "$build_dir" "$filename")" || return 0
    installed="$(kwin_effect_installed_file "$filename")" || return 0
    mkdir -p "$(dirname "$stamp")"
    kwin_effect_signature "$extra" "$built" "$installed" > "$stamp"
}

# Builds one KWin effect source tree and installs its plugin (plus any extra
# staged allowlist paths) with root privileges. Sets KWIN_EFFECT_RECONFIGURE to
# 0 when the already-installed binary was up to date.
kwin_effect_build_and_install() {
    local build_dir="$1" source_dir="$2" filename="$3" stamp="$4" extra_sig="$5" label="$6"
    shift 6
    local -a extra_allow=("$@")
    local -a allow=()
    local target_kwin_ver built plugin_dir log

    KWIN_EFFECT_RECONFIGURE=1
    target_kwin_ver="$(kwin_plugin_version)"
    if built="$(kwin_effect_built_file "$build_dir" "$filename" 2>/dev/null)"; then
        if [[ -n "$target_kwin_ver" && "$target_kwin_ver" != "unknown" ]] \
            && [[ "$(kwin_effect_plugin_version "$built")" != "$target_kwin_ver" ]]; then
            info "KWin version changed ($target_kwin_ver) — cleaning $label build cache..."
            rm -rf "$build_dir"
        fi
    fi

    prepare_build_dir "$build_dir"
    if ! cmake -G "$CMAKE_GENERATOR" -B "$build_dir" -S "$source_dir" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr >/dev/null; then
        warn "$label configuration failed; skipping KWin effect build."
        return 1
    fi

    log="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/${label}-build.log"
    mkdir -p "$(dirname "$log")"
    if ! caelestia_build cmake --build "$build_dir" -j"$BUILD_JOBS" -- -l "$BUILD_LOAD" >"$log" 2>&1; then
        warn "$label build failed. Full log: $log"
        show_build_errors "$log"
        return 1
    fi

    if kwin_effect_up_to_date "$stamp" "$build_dir" "$filename" "$extra_sig"; then
        info "$label already up to date; skipping system install."
        KWIN_EFFECT_RECONFIGURE=0
        return 0
    fi

    while IFS= read -r plugin_dir; do
        allow+=(--allow "${plugin_dir#/}/kwin/effects/plugins/$filename")
    done < <(kwin_plugin_roots)
    allow+=("${extra_allow[@]}")
    if ! install_staged_tree / "${allow[@]}" -- cmake --install "$build_dir"; then
        warn "$label system installation failed."
        return 1
    fi

    kwin_effect_record_install "$stamp" "$build_dir" "$filename" "$extra_sig"
    return 0
}

fi
