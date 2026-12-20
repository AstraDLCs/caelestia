#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETUP_SCRIPT="$REPO_ROOT/shell/scripts/krohnkite_setup.sh"

test_script_exists_and_is_executable() {
    [[ -f "$SETUP_SCRIPT" ]] || fail "setup script should exist at $SETUP_SCRIPT"
    [[ -x "$SETUP_SCRIPT" ]] || fail "setup script should be executable"
}

test_help_flag_displays_usage() {
    local output
    output="$(bash "$SETUP_SCRIPT" --help 2>&1)" || fail "setup script --help should exit with 0"
    assert_contains "$output" "Usage: krohnkite_setup.sh" "help output should include usage information"
}

test_status_outputs_valid_json() {
    local output
    output="$(bash "$SETUP_SCRIPT" --status 2>&1)" || fail "setup script --status should exit with 0"

    python3 -c '
import json, sys
data = json.loads(sys.argv[1])
for key in ["installed", "latest", "update_available", "download_url"]:
    if key not in data:
        sys.exit(1)
' "$output" || fail "setup script --status must emit JSON containing installed, latest, update_available, download_url"
}

test_download_url_is_https_kwinscript() {
    local output dl_url
    output="$(bash "$SETUP_SCRIPT" --status 2>&1)" || fail "setup script --status failed"
    dl_url="$(python3 -c 'import json, sys; print(json.loads(sys.argv[1]).get("download_url") or "")' "$output")"

    if [[ -n "$dl_url" ]]; then
        [[ "$dl_url" =~ ^https://.*\.kwinscript$ ]] || fail "download URL must be HTTPS and end with .kwinscript, got $dl_url"
    fi
}

download_helpers() {
    eval "$(extract_function "$SETUP_SCRIPT" verify_kwinscript)"
    eval "$(extract_function "$SETUP_SCRIPT" release_tag_of_url)"
    eval "$(extract_function "$SETUP_SCRIPT" download_kwinscript)"
    eval "$(extract_function "$SETUP_SCRIPT" install_release_url)"
    eval "$(grep -E '^KROHNKITE_(PINNED_VERSION|PINNED_ASSET|PINNED_URL|SHA256)=' "$SETUP_SCRIPT")"
}

stub_release_curl() {
    curl() {
        local arg prev="" url="" dest=""
        for arg in "$@"; do
            [[ "$prev" == "-o" ]] && dest="$arg"
            [[ "$arg" == https://* ]] && url="$arg"
            prev="$arg"
        done
        case "$url" in
            *.sha256)
                [[ -n "${KROHN_SUM:-}" ]] || return 22
                printf '%s  krohnkite.kwinscript\n' "$KROHN_SUM" > "$dest"
                ;;
            *) cp "$KROHN_ASSET" "$dest" ;;
        esac
    }
}

# A new upstream release publishes no checksum, so it cannot be installed: the pinned one is
# downloaded instead, rather than every install failing until the pin is bumped.
test_a_release_newer_than_the_pin_falls_back_to_the_pinned_one() {
    local out newest
    newest="https://codeberg.org/anametologin/Krohnkite/releases/download/9.9.9/krohnkite-9.9.9.kwinscript"

    out="$(
        download_helpers
        fetch_download_url() { printf '%s\n' "$newest"; }
        printf '%s\n' "$KROHNKITE_PINNED_URL"
        install_release_url
    )"

    assert_eq "$(printf '%s\n' "$out" | head -n1)" "$(printf '%s\n' "$out" | tail -n1)" \
        "the pinned release is what an install downloads"
    assert_contains "$out" "/0.9.11.0/" "from the release it was pinned from"
    assert_contains "$out" "krohnkite-0.9.11.0_e345c9a.kwinscript" \
        "and the asset whose hash is in the script"
}

test_the_pinned_release_is_downloaded_when_it_is_the_newest() {
    local out newest
    newest="https://codeberg.org/anametologin/Krohnkite/releases/download/0.9.11.0/krohnkite-0.9.11.0_e345c9a.kwinscript"

    out="$(
        download_helpers
        fetch_download_url() { printf '%s\n' "$newest"; }
        install_release_url
    )"

    assert_eq "$newest" "$out" "the newest release is used as it comes when it is the pinned one"
}

test_the_newest_release_is_downloaded_when_the_user_asks_for_it() {
    local out newest
    newest="https://codeberg.org/anametologin/Krohnkite/releases/download/9.9.9/krohnkite-9.9.9.kwinscript"

    out="$(
        download_helpers
        fetch_download_url() { printf '%s\n' "$newest"; }
        CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1
        install_release_url
    )"

    assert_eq "$newest" "$out" "asking for unverified downloads still gets the newest release"
}

test_download_refuses_an_asset_that_does_not_match_its_checksum() {
    local tmp out status
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        KROHN_SUM="$(printf 'something else\n' | sha256sum | cut -d' ' -f1)"
        stub_release_curl
        download_kwinscript "https://codeberg.org/a/b/raw/krohnkite.kwinscript" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 1 "$status" "an asset that does not match its checksum must not be installed"
    assert_contains "$out" "checksum mismatch" "and the reason has to be stated"
}

test_download_accepts_an_asset_that_matches_its_checksum() {
    local tmp out status
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        KROHN_SUM="$(sha256sum "$tmp/asset" | cut -d' ' -f1)"
        stub_release_curl
        download_kwinscript "https://codeberg.org/a/b/raw/krohnkite.kwinscript" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 0 "$status" "a published checksum that matches should be accepted"
    assert_not_contains "$out" "checksum mismatch" "without complaining about the asset"
    assert_file_exists "$tmp/download"
}

test_download_refuses_a_release_that_is_not_the_pinned_one() {
    local tmp out status
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        stub_release_curl
        download_kwinscript "https://codeberg.org/a/b/raw/krohnkite.kwinscript" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 1 "$status" "a release nobody has checked must not be installed quietly"
    assert_contains "$out" "publishes no checksum" "and the reason has to be stated"
    assert_contains "$out" "CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1" \
        "with the way to install it anyway named"
    assert_contains "$out" "SHA-256" "and the hash of what arrived, so it can be compared"
}

test_download_installs_a_release_that_is_not_pinned_when_the_user_says_so() {
    local tmp out status
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1
        stub_release_curl
        download_kwinscript "https://codeberg.org/a/b/raw/krohnkite.kwinscript" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 0 "$status" "the user's own decision to install an unverified release stands"
    assert_contains "$out" "unverified" "but it is said out loud"
    assert_file_exists "$tmp/download"
}

test_the_pinned_asset_hash_names_a_release() {
    local version
    version="$(sed -n 's/^KROHNKITE_PINNED_VERSION="\([^"]*\)"$/\1/p' "$SETUP_SCRIPT" | head -n1)"

    [[ -n "$version" ]] || fail "the script should name the release its hash was taken from"
    assert_file_matches "$SETUP_SCRIPT" '^KROHNKITE_SHA256="[0-9a-f]{64}"$' \
        "and carry a SHA-256 to check that release's asset against"
}

test_download_refuses_the_pinned_release_when_its_bytes_changed() {
    local tmp out status url
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"
    url="https://codeberg.org/anametologin/Krohnkite/releases/download/0.9.11.0/krohnkite.kwinscript"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        stub_release_curl
        download_kwinscript "$url" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 1 "$status" "an asset whose bytes changed under the pinned tag must not be installed"
    assert_contains "$out" "checksum mismatch" "and the reason has to be stated"
    assert_contains "$out" "got $(sha256sum "$tmp/asset" | cut -d' ' -f1)" "naming what arrived"
    assert_contains "$out" "expected $(sed -n 's/^KROHNKITE_SHA256="\([^"]*\)"$/\1/p' "$SETUP_SCRIPT" | head -n1)" \
        "and what the pinned release holds"
}

test_download_accepts_the_pinned_release_when_the_bytes_match_the_pin() {
    local tmp out status url
    tmp="$(new_tmpdir)"
    printf 'asset\n' > "$tmp/asset"
    url="https://codeberg.org/anametologin/Krohnkite/releases/download/0.9.11.0/krohnkite.kwinscript"

    out="$(
        download_helpers
        KROHN_ASSET="$tmp/asset"
        KROHNKITE_SHA256="$(sha256sum "$tmp/asset" | cut -d' ' -f1)"
        stub_release_curl
        download_kwinscript "$url" "$tmp/download" 2>&1
    )"
    status=$?

    assert_status 0 "$status" "the bytes the pin names are accepted"
    assert_not_contains "$out" "unverified" "without calling them unverified"
    assert_file_exists "$tmp/download"
}

run_tests
