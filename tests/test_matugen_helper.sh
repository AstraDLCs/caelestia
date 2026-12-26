#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/log.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/privileges.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/packages.sh"
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/lib/matugen.sh"

# The library names the programs it trusts by absolute path so a PATH this user can write
# cannot stand in for them. A stub here lives on PATH, so the lookup is pointed back at it;
# that the real lookup uses /usr/bin is covered by tests/test_tools.sh. A subshell inherits
# this definition, which is why one line covers every case in this file.
system_tool() { printf '%s\n' "$1"; }

stub_asset_curl() {
    MATUGEN_TEST_ASSET="$1"
    MATUGEN_TEST_DIGEST="${2-sha256:$(sha256sum "$1" | cut -d' ' -f1)}"
    curl() {
        local arg prev="" url="" dest=""
        for arg in "$@"; do
            [[ "$prev" == "-o" ]] && dest="$arg"
            [[ "$arg" == https://* ]] && url="$arg"
            prev="$arg"
        done
        case "$url" in
            https://api.github.com/repos/InioX/matugen/*)
                printf '{"assets":[{"name":"matugen-4.2.0-x86_64.tar.gz","browser_download_url":"https://github.com/InioX/matugen/releases/download/v4.2.0/matugen-4.2.0-x86_64.tar.gz","digest":"%s"}]}\n' "$MATUGEN_TEST_DIGEST"
                ;;
            *.sha256) return 22 ;;
            *) cp "$MATUGEN_TEST_ASSET" "$dest" ;;
        esac
    }
}

test_matugen_present_checks_path() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/tools"
    local tool p
    for tool in grep head sort sed cat; do
        p="$(command -v "$tool" 2>/dev/null || true)"
        [[ -n "$p" ]] && ln -s "$p" "$tmp/tools/$tool"
    done

    if (HOME="$tmp" PATH="$tmp/bin:$tmp/tools" matugen_present); then
        fail "matugen_present should return false when matugen is not on PATH"
    fi

    printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"

    if ! (HOME="$tmp" PATH="$tmp/bin:$tmp/tools" matugen_present); then
        fail "matugen_present should return true when matugen is on PATH"
    fi
}

test_matugen_present_rejects_outdated_version() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/tools"
    local tool p
    for tool in grep head sort sed cat; do
        p="$(command -v "$tool" 2>/dev/null || true)"
        [[ -n "$p" ]] && ln -s "$p" "$tmp/tools/$tool"
    done

    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"

    if (HOME="$tmp" PATH="$tmp/bin:$tmp/tools" matugen_present); then
        fail "matugen_present should return false when matugen version is < 4.2"
    fi
}

test_cleanup_legacy_cargo_matugen_removes_binaries() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/.cargo/bin"

    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/.cargo/bin/matugen"
    chmod +x "$tmp/.cargo/bin/matugen"

    (
        HOME="$tmp"
        PATH="/usr/bin:/bin"
        caelestia_sudo() { "$@"; }
        export -f caelestia_sudo
        cleanup_legacy_cargo_matugen
    )

    assert_file_missing "$tmp/.cargo/bin/matugen" "cargo matugen should be removed"
}

test_ensure_matugen_reports_success_when_present() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"

    (
        HOME="$tmp"
        BASE_DISTRO=arch
        PATH="$tmp/bin:/usr/bin:/bin"
        if ! ensure_matugen; then
            exit 1
        fi
    ) || fail "ensure_matugen should succeed when matugen is present on PATH"
}

# tar writes member names as the archive states them, so an entry above the extraction
# directory lands in the user's own files. The pinned release is unpacked without a
# privilege prompt, which makes the entries the only thing standing between an archive and
# the tree it is emptied into.
test_install_matugen_github_refuses_an_archive_that_escapes_the_extraction_directory() {
    local tmp out status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    : > "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" \
        --transform='s,^,../,' matugen 2>/dev/null

    out="$(
        HOME="$tmp"
        caelestia_sudo() {
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f curl

        install_matugen_github 2>&1
    )"
    status=$?

    assert_status 1 "$status" "an archive with an escaping entry must not be unpacked"
    assert_contains "$out" "Refusing to unpack" "and the refusal has to be said out loud"
    assert_file_missing "$tmp/usr/local/bin/matugen" "nothing from it may be installed"
}

test_install_matugen_github_installs_the_pinned_release() {
    local tmp out status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    touch "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" matugen

    out="$(
        HOME="$tmp"
        caelestia_sudo() {
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f curl

        install_matugen_github 2>&1
    )"
    status=$?

    assert_status 0 "$status" "install_matugen_github should succeed when the pinned asset exists"
    assert_contains "$out" "releases/download/v4.2.0/matugen-4.2.0-x86_64.tar.gz" \
        "the download must come from the pinned release rather than from latest"
    assert_contains "$out" "matches the release" "and the digest the release reported has to be checked"
    assert_file_exists "$tmp/usr/local/bin/matugen" "github release binary should be installed"
}

test_install_matugen_github_refuses_an_asset_that_does_not_match_the_reported_digest() {
    local tmp out status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    touch "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" matugen

    out="$(
        HOME="$tmp"
        caelestia_sudo() {
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" "sha256:$(printf 'something else\n' | sha256sum | cut -d' ' -f1)"
        export -f curl

        install_matugen_github 2>&1
    )"
    status=$?

    assert_status 1 "$status" "an archive that does not match the reported digest must not be installed"
    assert_contains "$out" "Checksum mismatch" "and the reason has to be stated"
    assert_file_missing "$tmp/usr/local/bin/matugen" "nothing from it may be installed"
}

test_install_matugen_github_refuses_a_release_with_no_digest_anywhere() {
    local tmp out status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    touch "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" matugen

    out="$(
        HOME="$tmp"
        caelestia_sudo() { return 0; }
        export -f caelestia_sudo

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" ""
        export -f curl

        install_matugen_github 2>&1
    )"
    status=$?

    assert_status 1 "$status" "an archive with no published hash must not be unpacked"
    assert_contains "$out" "No published checksum" "the missing hash has to be reported"
    assert_contains "$out" "CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1" "and the way to accept it named"
    assert_file_missing "$tmp/usr/local/bin/matugen" "nothing may be installed without a hash"
}

test_install_matugen_github_installs_unverified_once_the_user_opts_in() {
    local tmp out status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    touch "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" matugen

    out="$(
        HOME="$tmp"
        CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1
        caelestia_sudo() {
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo
        export CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" ""
        export -f curl

        install_matugen_github 2>&1
    )"
    status=$?

    assert_status 0 "$status" "the documented opt-out should let the install run"
    assert_contains "$out" "CAELESTIA_ALLOW_UNVERIFIED_DOWNLOAD=1" "and say that it did"
    assert_file_exists "$tmp/usr/local/bin/matugen" "so the binary is installed"
}

test_install_matugen_debian_falls_back_to_cargo() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/.cargo/bin"

    (
        HOME="$tmp"
        caelestia_sudo() {
            if [[ "$1" == "dd" ]]; then
                return 1
            fi
            if [[ "$1" == "cp" || "$1" == "install" || "$1" == "chmod" ]]; then
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo
        cargo() {
            if [[ "$1" == "install" ]]; then
                touch "$tmp/.cargo/bin/matugen"
                chmod +x "$tmp/.cargo/bin/matugen"
                return 0
            fi
            return 1
        }
        export -f cargo

        curl() { return 1; }
        export -f curl

        if ! install_matugen_debian; then
            exit 1
        fi
    ) || fail "install_matugen_debian should succeed via cargo fallback"

    assert_file_exists "$tmp/.cargo/bin/matugen" "cargo should install matugen when github download fails"
}

test_install_matugen_fedora_uses_github_when_copr_fails() {
    local tmp status
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/usr/local/bin" "$tmp/assets"

    touch "$tmp/assets/matugen"
    chmod +x "$tmp/assets/matugen"
    tar -czf "$tmp/assets/matugen-4.2.0-x86_64.tar.gz" -C "$tmp/assets" matugen

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        caelestia_sudo() {
            if [[ "$1" == "dnf" ]]; then
                return 1
            fi
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo

        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should succeed via github release when COPR fails"

    assert_file_exists "$tmp/usr/local/bin/matugen" "github release binary should be installed on fedora when copr fails"
}

test_install_matugen_fedora_falls_back_to_cargo_when_copr_and_github_fail() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/.cargo/bin"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        caelestia_sudo() {
            if [[ "$1" == "dnf" ]]; then
                return 1
            fi
            if [[ "$1" == "dd" ]]; then
                return 1
            fi
            if [[ "$1" == "cp" || "$1" == "install" || "$1" == "chmod" ]]; then
                return 0
            fi
            "$@"
        }
        export -f caelestia_sudo

        curl() { return 1; }
        export -f curl

        cargo() {
            if [[ "$1" == "install" ]]; then
                touch "$tmp/.cargo/bin/matugen"
                chmod +x "$tmp/.cargo/bin/matugen"
                return 0
            fi
            return 1
        }
        export -f cargo

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should succeed via cargo fallback when COPR and GitHub fail"

    assert_file_exists "$tmp/.cargo/bin/matugen" "cargo should install matugen when fedora copr and github fail"
}

make_matugen_asset() {
    local dir="$1"
    mkdir -p "$dir"
    touch "$dir/matugen"
    chmod +x "$dir/matugen"
    tar -czf "$dir/matugen-4.2.0-x86_64.tar.gz" -C "$dir" matugen
}

assert_call_order() {
    local log="$1" first="$2" second="$3" message="$4"
    local line1 line2
    line1="$(grep -nF -- "$first" "$log" | head -n1 | cut -d: -f1)"
    line2="$(grep -nF -- "$second" "$log" | head -n1 | cut -d: -f1)"
    if [[ -z "$line1" || -z "$line2" || "$line1" -ge "$line2" ]]; then
        fail "$message (expected '$first' before '$second' in $(cat "$log"))"
    fi
}

test_install_matugen_fedora_upgrades_and_scopes_copr_when_old_package_present() {
    local tmp calls
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" && "$2" == "upgrade" ]]; then
                printf '4.2.0\n' > "$tmp/rpm_ver"
                printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/bin/matugen"
                chmod +x "$tmp/bin/matugen"
                return 0
            fi
            [[ "$1" == "dnf" ]]
        }
        curl() { return 1; }
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should upgrade matugen when an older RPM is already installed"

    calls="$(cat "$tmp/calls.log")"
    assert_contains "$calls" "dnf copr enable -y avengemedia/danklinux" "should enable the COPR repo"
    assert_contains "$calls" "dnf config-manager setopt copr:copr.fedorainfracloud.org:avengemedia:danklinux.includepkgs=matugen" "should scope the COPR to matugen"
    assert_contains "$calls" "dnf upgrade -y matugen" "should run dnf upgrade when matugen RPM is already installed"
    assert_not_contains "$calls" "dnf install -y matugen" "should not short-circuit on a no-op dnf install"
    assert_call_order "$tmp/calls.log" "dnf copr enable -y avengemedia/danklinux" "dnf config-manager setopt" "should scope COPR after enabling it"
    assert_call_order "$tmp/calls.log" "dnf config-manager setopt" "dnf upgrade -y matugen" "should scope COPR before upgrading matugen"
}

test_install_matugen_fedora_installs_and_scopes_copr_when_not_present() {
    local tmp calls
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ -f "$tmp/rpm_ver" ]]; }
        rpm() { [[ "$1" == "-q" && -f "$tmp/rpm_ver" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" && "$2" == "install" ]]; then
                printf '4.2.0\n' > "$tmp/rpm_ver"
                printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/bin/matugen"
                chmod +x "$tmp/bin/matugen"
                return 0
            fi
            [[ "$1" == "dnf" ]]
        }
        curl() { return 1; }
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should install matugen when no RPM is present"

    calls="$(cat "$tmp/calls.log")"
    assert_contains "$calls" "dnf config-manager setopt copr:copr.fedorainfracloud.org:avengemedia:danklinux.includepkgs=matugen" "should scope the COPR to matugen on fresh install"
    assert_contains "$calls" "dnf install -y matugen" "should run dnf install when matugen is not installed yet"
    assert_call_order "$tmp/calls.log" "dnf copr enable -y avengemedia/danklinux" "dnf config-manager setopt" "should scope COPR after enabling it"
    assert_call_order "$tmp/calls.log" "dnf config-manager setopt" "dnf install -y matugen" "should scope COPR before installing matugen"
}

test_install_matugen_fedora_falls_back_to_dnf4_config_manager() {
    local tmp calls
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin"
    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" && "$2" == "config-manager" && "$3" == "setopt" ]]; then
                return 2
            fi
            if [[ "$1" == "dnf" && "$2" == "upgrade" ]]; then
                printf '4.2.0\n' > "$tmp/rpm_ver"
                printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/bin/matugen"
                chmod +x "$tmp/bin/matugen"
                return 0
            fi
            [[ "$1" == "dnf" ]]
        }
        curl() { return 1; }
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should fall back to DNF4 config-manager syntax"

    calls="$(cat "$tmp/calls.log")"
    assert_contains "$calls" "dnf config-manager --save --setopt=copr:copr.fedorainfracloud.org:avengemedia:danklinux.includepkgs=matugen" "should use DNF4 --save --setopt fallback"
    assert_call_order "$tmp/calls.log" "dnf config-manager --save --setopt=" "dnf upgrade -y matugen" "should scope COPR via DNF4 before upgrading"
}

test_install_matugen_fedora_disables_copr_and_falls_back_when_scoping_fails() {
    local tmp out calls
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/usr/local/bin" "$tmp/assets"
    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"
    make_matugen_asset "$tmp/assets"

    out="$(
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" && "$2" == "config-manager" ]]; then
                return 1
            fi
            if [[ "$1" == "dnf" ]]; then
                return 0
            fi
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f package_present rpm caelestia_sudo curl

        install_matugen_fedora 2>&1
    )" || fail "install_matugen_fedora should fall back to GitHub when COPR scoping fails"

    calls="$(cat "$tmp/calls.log")"
    assert_contains "$out" "Could not scope COPR" "should warn when scoping fails"
    assert_contains "$calls" "dnf copr disable -y avengemedia/danklinux" "should disable the unscoped COPR"
    assert_not_contains "$calls" "dnf upgrade -y matugen" "should not upgrade from an unscoped COPR"
    assert_file_exists "$tmp/usr/local/bin/matugen" "github fallback should run when COPR cannot be scoped"
}

test_install_matugen_fedora_disables_copr_when_dnf_upgrade_fails() {
    local tmp calls
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/usr/local/bin" "$tmp/assets"
    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"
    make_matugen_asset "$tmp/assets"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" && "$2" == "upgrade" ]]; then
                return 1
            fi
            if [[ "$1" == "dnf" ]]; then
                return 0
            fi
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should fall back to GitHub when dnf upgrade fails"

    calls="$(cat "$tmp/calls.log")"
    assert_contains "$calls" "dnf copr disable -y avengemedia/danklinux" "should disable COPR when dnf upgrade fails so Discover does not stall on missing GPG key"
    assert_file_exists "$tmp/usr/local/bin/matugen" "github fallback should run when dnf upgrade fails"
}

test_install_matugen_fedora_falls_back_to_github_when_copr_leaves_old_version() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/usr/local/bin" "$tmp/assets"
    printf '#!/bin/sh\necho "matugen 3.1.0"\n' > "$tmp/bin/matugen"
    chmod +x "$tmp/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"
    make_matugen_asset "$tmp/assets"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            printf '%s\n' "$*" >> "$tmp/calls.log"
            if [[ "$1" == "dnf" ]]; then
                return 0
            fi
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should fall back to GitHub when COPR still leaves matugen < 4.2"

    assert_file_exists "$tmp/usr/local/bin/matugen" "github fallback should run if matugen remains outdated after dnf upgrade"
    assert_contains "$(cat "$tmp/calls.log")" "dnf copr disable -y avengemedia/danklinux" "should disable COPR when RPM stays outdated"
}

test_install_matugen_fedora_checks_rpm_version_even_when_path_shadows_it() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/local/bin" "$tmp/usr/local/bin" "$tmp/assets"
    printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/local/bin/matugen"
    chmod +x "$tmp/local/bin/matugen"
    printf '3.1.0\n' > "$tmp/rpm_ver"
    make_matugen_asset "$tmp/assets"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="$tmp/local/bin:/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { [[ "$1" == "-q" ]] && cat "$tmp/rpm_ver"; }
        caelestia_sudo() {
            if [[ "$1" == "dnf" ]]; then
                return 0
            fi
            if [[ "$1" == "install" ]]; then
                cp "$4" "$tmp/usr/local/bin/matugen"
                return 0
            fi
            "$@"
        }
        stub_asset_curl "$tmp/assets/matugen-4.2.0-x86_64.tar.gz"
        export -f package_present rpm caelestia_sudo curl

        if ! install_matugen_fedora; then
            exit 1
        fi
    ) || fail "install_matugen_fedora should detect outdated RPM even when a newer binary shadows it on PATH"

    assert_file_exists "$tmp/usr/local/bin/matugen" "should not falsely claim DNF success when RPM stays at 3.1.0"
}

test_cleanup_legacy_cargo_matugen_respects_fedora_rpm_version() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/.cargo/bin"
    printf '#!/bin/sh\necho "matugen 4.2.0"\n' > "$tmp/.cargo/bin/matugen"
    chmod +x "$tmp/.cargo/bin/matugen"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { printf '3.1.0\n'; }
        export -f package_present rpm
        cleanup_legacy_cargo_matugen
    )
    assert_file_exists "$tmp/.cargo/bin/matugen" "should keep working 4.2.0 fallback while Fedora RPM is still 3.1.0"

    (
        HOME="$tmp"
        BASE_DISTRO="fedora"
        PATH="/usr/bin:/bin"
        package_present() { [[ "$1" == "matugen" ]]; }
        rpm() { printf '4.2.0\n'; }
        export -f package_present rpm
        cleanup_legacy_cargo_matugen
    )
    assert_file_missing "$tmp/.cargo/bin/matugen" "should remove cargo matugen once Fedora RPM reaches 4.2.0"
}

test_fedora_packages_delegates_matugen_to_helper() {
    local fedora
    fedora="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/installer/distro/fedora/packages.sh"
    assert_file_contains "$fedora" 'if matugen_package_current && matugen_present; then' \
        "Fedora installer must verify RPM version before skipping matugen"
    assert_file_contains "$fedora" 'if install_matugen_fedora; then' \
        "Fedora installer must route outdated or missing matugen through install_matugen_fedora"
    assert_file_not_contains "$fedora" 'if package_present matugen; then' \
        "Fedora installer must not short-circuit on an outdated matugen RPM"
}

run_tests
