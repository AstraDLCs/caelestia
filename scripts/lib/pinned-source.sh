#!/usr/bin/env bash
if [[ -z "${CAELESTIA_PINNED_SOURCE_SOURCED:-}" ]]; then
CAELESTIA_PINNED_SOURCE_SOURCED=1

# Fetches a git source at an exact commit into the shared dependency cache and
# prints the directory. Reuses a cache entry that already sits at the revision.
fetch_pinned_git_source() {
    local name="$1" url="$2" rev="$3" marker="${4:-CMakeLists.txt}"
    local deps_dir dest tmp current

    deps_dir="${CAELESTIA_DEPS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde}"
    dest="${deps_dir}/${name}-${rev}"

    [[ "$rev" =~ ^[0-9a-f]{40}$ ]] || {
        printf 'Invalid %s revision\n' "$name" >&2
        return 1
    }

    if [[ -e "$dest/$marker" ]]; then
        current="$(git -C "$dest" rev-parse HEAD 2>/dev/null || true)"
        if [[ "$current" == "$rev" ]]; then
            printf '%s\n' "$dest"
            return 0
        fi
        printf '%s cache has revision %s, expected %s\n' "$name" "$current" "$rev" >&2
        return 1
    fi

    command -v git >/dev/null 2>&1 || {
        printf 'git is required to fetch %s\n' "$name" >&2
        return 1
    }

    mkdir -p "$deps_dir"
    tmp="$(mktemp -d "${deps_dir}/.${name}.XXXXXX")" || return 1
    if ! {
        git clone --quiet --filter=blob:none "$url" "$tmp" &&
            git -C "$tmp" fetch --quiet --depth 1 origin "$rev" &&
            git -C "$tmp" checkout --quiet --detach "$rev"
    }; then
        rm -rf "$tmp"
        return 1
    fi

    current="$(git -C "$tmp" rev-parse HEAD)"
    if [[ "$current" != "$rev" ]]; then
        rm -rf "$tmp"
        printf '%s checkout did not resolve to the pinned revision\n' "$name" >&2
        return 1
    fi

    mv "$tmp" "$dest"
    printf '%s\n' "$dest"
}

fi
