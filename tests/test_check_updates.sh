#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKER="$REPO_ROOT/src/bin/caelestia-check-updates"
REAL_GIT="$(command -v git)"

setup_env() {
    local root="$1" installed_version="$2" dnf_body="$3"
    local home="$root/home" bin="$root/bin" work="$root/work"
    local repo="$home/.cache/caelestia-kde/upstream.git"

    mkdir -p "$home/.config/quickshell/caelestia" "$home/.cache/caelestia-kde" "$bin" "$work"
    printf 'VERSION=%s\n' "$installed_version" > "$home/.config/quickshell/caelestia/.current_version"
    printf 'main\n' > "$home/.config/quickshell/caelestia/.update_branch"

    "$REAL_GIT" init -q -b main "$work"
    "$REAL_GIT" -C "$work" config user.name "Test"
    "$REAL_GIT" -C "$work" config user.email "test@example.com"
    echo "one" > "$work/file"
    "$REAL_GIT" -C "$work" add file
    GIT_COMMITTER_DATE="2026-01-01T00:00:00Z" "$REAL_GIT" -C "$work" commit -q -m "v2.8.0"
    GIT_COMMITTER_DATE="2026-01-01T00:00:00Z" "$REAL_GIT" -C "$work" tag -a v2.8.0 -m "v2.8.0"
    echo "two" > "$work/file"
    "$REAL_GIT" -C "$work" add file
    GIT_COMMITTER_DATE="2026-01-02T00:00:00Z" "$REAL_GIT" -C "$work" commit -q -m "v3.0.0"
    GIT_COMMITTER_DATE="2026-01-02T00:00:00Z" "$REAL_GIT" -C "$work" tag -a v3.0.0 -m "v3.0.0"
    "$REAL_GIT" clone -q --bare "$work" "$repo"

    stub_bin "$bin" git "for arg in \"\$@\"; do
    case \"\$arg\" in
        ls-remote|fetch) exit 0 ;;
    esac
done
exec '$REAL_GIT' \"\$@\""
    stub_bin "$bin" checkupdates "exit 0"
    stub_bin "$bin" flatpak "exit 0"
    stub_bin "$bin" apt-get "exit 0"
    stub_bin "$bin" dnf "$dnf_body"
}

run_checker() {
    local root="$1"
    HOME="$root/home" \
        XDG_STATE_HOME="$root/home/.local/state" \
        CAELESTIA_LIB_DIR="$REPO_ROOT/scripts/lib" \
        PATH="$root/bin:/usr/bin:/bin" \
        bash "$CHECKER"
}

TMPDIRS=()
trap 'rm -rf "${TMPDIRS[@]}"' EXIT

test_up_to_date_main_writes_zero_and_deduplicates_system_notices() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "cat <<'EOF'
foo.x86_64    1.2-1.fc45    updates
bar.noarch    2.0-1.fc45    fedora
EOF
exit 100"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly on first run"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 2" "$(cat "$counts")" "up-to-date main records 0 caelestia pending instead of empty"
    assert_file_exists "$notice"
    assert_file_matches "$notice" '^0\|2\|main\|' "first run emits the system update notice"

    rm -f "$notice"
    run_checker "$root"
    assert_status 0 $? "checker exits cleanly on second run"
    assert_file_missing "$notice"
    assert_eq "0 2" "$(cat "$counts")" "cached counts remain intact across repeat runs"
}

test_dnf_empty_output_counts_zero() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "exit 0"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly when dnf has no output"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 0" "$(cat "$counts")" "empty dnf output counts as 0 packages, not 1"
    assert_file_missing "$notice"
}

test_dnf_obsoleting_packages_are_not_counted_as_updates() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "cat <<'EOF'
Obsoleting packages
darkly.x86_64              0.6.1-1.fc45 copr:copr.fedorainfracloud.org:deltacopy:darkly
    darkly.x86_64          0.6.1-1.fc45 copr:copr.fedorainfracloud.org:deltacopy:darkly
kpipewire-devel.i686       6.8.4-2.fc45 updates
    kpipewire-devel.x86_64 6.8.4-2.fc45 updates
kpipewire-devel.x86_64     6.8.4-2.fc45 updates
    kpipewire-devel.x86_64 6.8.4-2.fc45 updates
EOF
exit 100"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly when dnf only lists obsoleting packages"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 0" "$(cat "$counts")" "dnf obsoleting packages block counts as 0 updates"
    assert_file_missing "$notice"
}

test_dnf_counts_real_upgrades_before_obsoleting_and_security_sections() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "cat <<'EOF'
alpha.x86_64               1.0-2.fc45   updates
beta.noarch                3.4-1.fc45   fedora

Obsoleting Packages
darkly.x86_64              0.6.1-1.fc45 copr
    darkly.x86_64          0.6.1-1.fc45 copr
Security: kernel-core-6.12.0 is an installed security update
EOF
exit 100"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly on mixed dnf output"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 2" "$(cat "$counts")" "only real upgrade rows before Obsoleting/Security are counted"
    assert_file_exists "$notice"
    assert_file_matches "$notice" '^0\|2\|main\|' "notice reports the 2 real package updates"
}

test_dnf_error_exit_ignores_stdout_messages() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "echo 'Error: Failed to download metadata'
exit 1"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly when dnf fails"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 0" "$(cat "$counts")" "dnf error exit must not count stdout messages as updates"
    assert_file_missing "$notice"
}

test_dnf_ignores_headers_handles_security_before_upgrades_and_wrapped_rows() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "3.0.0" "cat <<'EOF'
Last metadata expiration check: 0:12:34 ago on Mon Jan 01 00:00:00 2026.
Updating and loading repositories:
Fedora 45 - x86_64
Repositories loaded.
Security: kernel-core-6.12.0 is an installed security update

very-long-package-name-that-wraps.x86_64
    1.2.3-4.fc45    updates
normal.noarch    1.0-1.fc45    fedora
Obsoleting packages
darkly.x86_64    0.6.1-1.fc45    copr
EOF
exit 100"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly on headers, security lines, and wrapped rows"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "0 2" "$(cat "$counts")" "headers and obsoleting rows ignored while wrapped and normal upgrades count"
    assert_file_exists "$notice"
    assert_file_matches "$notice" '^0\|2\|main\|' "notice reports the 2 real package updates"
}

test_older_installed_release_counts_newer_tags() {
    local root counts notice
    root="$(new_tmpdir)"
    TMPDIRS+=("$root")

    setup_env "$root" "2.8.0" "exit 0"

    run_checker "$root"
    assert_status 0 $? "checker exits cleanly when behind on main"

    counts="$root/home/.cache/caelestia-kde/last_update_counts"
    notice="$root/home/.local/state/caelestia/update-notice"
    assert_eq "1 0" "$(cat "$counts")" "one newer release is counted accurately"
    assert_file_exists "$notice"
    assert_file_matches "$notice" '^1\|0\|main\|' "notice reports 1 caelestia update"
}

run_tests
