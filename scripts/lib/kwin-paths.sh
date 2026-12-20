#!/usr/bin/env bash
if [[ -z "${CAELESTIA_KWIN_PATHS_SOURCED:-}" ]]; then
CAELESTIA_KWIN_PATHS_SOURCED=1

# Prints every plausible system Qt plugin root, most authoritative first. The
# discovered root covers source builds and custom prefixes; the fixed list keeps
# multiarch layouts working when qtpaths6 is absent or points elsewhere.
kwin_plugin_roots() {
    local root
    local -a roots=()
    local -A seen=()

    if command -v qtpaths6 >/dev/null 2>&1; then
        root="$(qtpaths6 --query QT_INSTALL_PLUGINS 2>/dev/null || true)"
        [[ -n "$root" ]] && roots+=("$root")
    fi
    roots+=(
        /usr/lib/qt6/plugins
        /usr/lib64/qt6/plugins
        /usr/local/lib/qt6/plugins
        /usr/local/lib64/qt6/plugins
        /usr/lib/x86_64-linux-gnu/qt6/plugins
        /usr/lib/aarch64-linux-gnu/qt6/plugins
        /usr/lib/arm-linux-gnueabihf/qt6/plugins
    )

    for root in "${roots[@]}"; do
        root="${root%/}"
        [[ -n "$root" ]] || continue
        [[ -n "${seen[$root]:-}" ]] && continue
        seen[$root]=1
        printf '%s\n' "$root"
    done
}

# Finds an installed file below a KWin plugin root. The argument is the path
# relative to the Qt plugin root, e.g. kwin/effects/plugins/effect.so.
kwin_find_installed_file() {
    local relative="$1" root candidate
    while IFS= read -r root; do
        candidate="$root/$relative"
        if [[ -f "$candidate" ]]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done < <(kwin_plugin_roots)
    return 1
}

# Removes every key in a KConfig group without hardcoding the group's key list.
kwin_remove_config_group() {
    local file="$1" group="$2" dump key
    command -v kreadconfig6 >/dev/null 2>&1 || return 0
    command -v kwriteconfig6 >/dev/null 2>&1 || return 0
    dump="$(kreadconfig6 --file "$file" --dump 2>/dev/null || true)"
    [[ -n "$dump" ]] || return 0

    while IFS= read -r key; do
        [[ -n "$key" ]] || continue
        kwriteconfig6 --file "$file" --group "$group" --key "$key" --delete 2>/dev/null || true
    done < <(printf '%s\n' "$dump" | awk -v target="$group" '
        /^Group: / { in_group = (substr($0, 8) == target); next }
        /^\[/ { in_group = (substr($0, 2, length($0) - 2) == target); next }
        !in_group { next }
        /^[[:space:]]+[^[:space:]][^:=]*[:=]/ {
            line = $0
            sub(/^[[:space:]]+/, "", line)
            sub(/[[:space:]]*[:=].*/, "", line)
            print line
        }
    ')
}

fi
