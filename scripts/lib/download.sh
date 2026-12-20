#!/usr/bin/env bash
if [[ -z "${CAELESTIA_DOWNLOAD_SOURCED:-}" ]]; then
CAELESTIA_DOWNLOAD_SOURCED=1

source "${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}/scripts/lib/tools.sh"

file_sha256() {
    local sha256sum cut
    sha256sum="$(system_tool sha256sum)"
    cut="$(system_tool cut)"
    "$sha256sum" "$1" | "$cut" -d' ' -f1
}

fetch_asset() {
    local url="$1" dest="$2" curl
    shift 2
    curl="$(system_tool curl)"
    "$curl" -fsSL --connect-timeout 10 "$@" "$url" -o "$dest"
}

verify_download() {
    local url="$1" file="$2" sidecar expected cut
    cut="$(system_tool cut)"
    sidecar="$(mktemp)"
    if ! fetch_asset "$url.sha256" "$sidecar" 2>/dev/null; then
        rm -f "$sidecar"
        return 2
    fi
    expected="$("$cut" -d' ' -f1 < "$sidecar")"
    rm -f "$sidecar"
    [[ -n "$expected" ]] || return 2
    [[ "$expected" == "$(file_sha256 "$file")" ]]
}

asset_matches_digest() {
    local file="$1" digest="$2"

    case "$digest" in
        sha256:*) ;;
        *) return 2 ;;
    esac
    [[ "${digest#sha256:}" == "$(file_sha256 "$file")" ]]
}

is_own_release() {
    local url="$1"
    case "$url" in
        https://github.com/caelestia-kde/*/releases/download/* | https://github.com/ladybug-me/*/releases/download/*) return 0 ;;
        *) return 1 ;;
    esac
}

unverified_download_allowed() {
    [[ "${CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD:-0}" == "1" ]]
}

release_digest_for_url() {
    local url="$1" owner project tag name rest release_json digest api curl jq attempt
    local -a auth=()

    case "$url" in
        https://github.com/*/releases/download/*/*) ;;
        *) return 0 ;;
    esac

    curl="$(system_tool curl)"
    jq="$(system_tool jq)"
    [[ -n "$curl" && -n "$jq" ]] || return 0

    IFS=/ read -r owner project _ _ tag rest <<< "${url#https://github.com/}"
    name="${rest##*/}"
    api="https://api.github.com/repos/${owner}/${project}/releases/tags/${tag}"

    if [[ -n "${GITHUB_TOKEN:-${GH_TOKEN:-}}" ]]; then
        auth=(-H "Authorization: Bearer ${GITHUB_TOKEN:-$GH_TOKEN}")
    fi

    for attempt in 1 2 3; do
        release_json="$("$curl" -fsSL "${auth[@]}" "$api" 2>/dev/null || true)"
        if [[ -n "$release_json" ]]; then
            break
        fi
        sleep 2
    done
    [[ -n "$release_json" ]] || return 0

    digest="$(printf '%s' "$release_json" | "$jq" -r --arg name "$name" '
        first(.assets[] | select(.name == $name)) | .digest // ""
    ' 2>/dev/null || true)"
    printf '%s\n' "$digest"
}

fetch_verified_asset() {
    local url="$1" dest="$2" digest="${3:-}" verb="${4:-install}" already="${5:-}" status=0

    if [[ "$already" != "downloaded" ]]; then
        if ! fetch_asset "$url" "$dest" 2>/dev/null; then
            err "Failed to download $url."
            return 1
        fi
    fi

    [[ -n "$digest" ]] || digest="$(release_digest_for_url "$url")"

    asset_matches_digest "$dest" "$digest" || status=$?
    if [[ "$status" -eq 2 ]]; then
        verify_download "$url" "$dest" || status=$?
    fi

    case "$status" in
        0)
            info "Checksum for $url matches the release."
            return 0
            ;;
        1)
            err "Checksum mismatch for $url - not ${verb}ing it."
            return 1
            ;;
        2) ;;
    esac

    if is_own_release "$url"; then
        warn "Our release publishes no checksum for $url (SHA-256 $(file_sha256 "$dest"))."
    else
        warn "No published checksum for $url (SHA-256 $(file_sha256 "$dest"))."
    fi
    if ! unverified_download_allowed; then
        err "Refusing to $verb $url unverified; set CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1 to accept it."
        return 1
    fi
    warn "${verb^}ing $url unverified because CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1 is set."
}

archive_entries_are_safe() {
    local archive="$1" names listing line type mode name tar normalized
    tar="$(system_tool tar)"

    names="$("$tar" -tf "$archive" 2>/dev/null)" || return 1
    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        normalized="$name"
        while [[ "$normalized" == ./* ]]; do
            normalized="${normalized#./}"
        done
        [[ -n "$normalized" ]] || continue
        case "$normalized" in
            /*) return 1 ;;
        esac
        case "/$normalized/" in
            */../*|*/./*) return 1 ;;
        esac
        case "$normalized" in
            ..|*/..) return 1 ;;
        esac
    done <<< "$names"

    listing="$("$tar" -tvf "$archive" 2>/dev/null)" || return 1
    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        type="${line:0:1}"
        case "$type" in
            -|d) ;;
            *) return 1 ;;
        esac
        mode="${line%% *}"
        case "$mode" in
            *s*|*S*) return 1 ;;
        esac
    done <<< "$listing"
    return 0
}

fi
