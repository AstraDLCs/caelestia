#!/usr/bin/env bash

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETUP_SCRIPT="$REPO_ROOT/shell/scripts/face_auth_setup.sh"
STATUS_SCRIPT="$REPO_ROOT/src/kde/shells/caelestia.desktop/contents/lockscreen/scripts/face-auth-status.sh"

make_env() {
    local tmp
    tmp="$(new_tmpdir)"
    mkdir -p "$tmp/bin" "$tmp/pam.d" "$tmp/vendor" "$tmp/security" "$tmp/config"
    printf '%s\n' "$tmp"
}

run_setup() {
    local tmp="$1"
    shift
    env PATH="$tmp/bin:/usr/bin:/bin" \
        CAELESTIA_FACE_PAM_FILE="$tmp/pam.d/kde-face" \
        CAELESTIA_FACE_PAM_VENDOR_FILES="$tmp/vendor/kde-face" \
        CAELESTIA_FACE_PAM_SECURITY_DIRS="$tmp/security" \
        XDG_CONFIG_HOME="$tmp/config" \
        bash "$SETUP_SCRIPT" "$@"
}

run_lock_status() {
    local tmp="$1" provider="${2:-howdy}"
    env PATH="$tmp/bin:/usr/bin:/bin" \
        CAELESTIA_FACE_PAM_FILES="$tmp/pam.d/kde-face" \
        XDG_CONFIG_HOME="$tmp/config" \
        sh "$STATUS_SCRIPT" "$provider"
}

test_status_reports_missing_providers_and_pam() {
    local tmp out
    tmp="$(make_env)"

    out="$(run_setup "$tmp" --status)"
    assert_contains "$out" "HOWDY=missing" "a system without howdy reports it missing"
    assert_contains "$out" "VISAGE=missing" "and likewise visage"
    assert_contains "$out" "PAM=missing" "and no face PAM service yet"
    assert_contains "$out" "PAM_MANAGED=no" "and nothing is managed"
}

test_status_reports_matching_provider_and_managed_file() {
    local tmp out
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'
    : > "$tmp/security/pam_howdy.so"
    cat > "$tmp/pam.d/kde-face" <<'EOF'
#%PAM-1.0
# Managed by Caelestia face authentication setup.
auth    required    pam_howdy.so    max-tries=1
EOF

    out="$(run_setup "$tmp" --status)"
    assert_contains "$out" "HOWDY=installed" "the provider binary is detected"
    assert_contains "$out" "PAM=howdy" "and the PAM service names its module"
    assert_contains "$out" "PAM_MANAGED=yes" "with the Caelestia marker"
}

test_setup_writes_managed_howdy_pam_config() {
    local tmp out status
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'
    : > "$tmp/security/pam_howdy.so"

    out="$(run_setup "$tmp" --provider howdy 2>&1)"
    status=$?

    assert_status 0 "$status" "writing a managed PAM file should succeed"
    assert_contains "$out" "Configured" "the run should report what it did"
    assert_file_contains "$tmp/pam.d/kde-face" '# Managed by Caelestia face authentication setup.' \
        "the file should be marked as Caelestia-managed"
    assert_file_contains "$tmp/pam.d/kde-face" 'pam_howdy.so' "and should use howdy's module"
    assert_file_contains "$tmp/pam.d/kde-face" 'max-tries=1' "with the upstream attempt limit"
    assert_eq "howdy" "$(run_setup "$tmp" --status | awk -F= '$1=="PAM"{print $2}')" \
        "a subsequent status should see howdy"
}

test_setup_writes_visage_pam_config() {
    local tmp out status
    tmp="$(make_env)"
    stub_bin "$tmp/bin" visage 'exit 0'
    : > "$tmp/security/pam_visage.so"

    out="$(run_setup "$tmp" --provider visage 2>&1)"
    status=$?

    assert_status 0 "$status" "writing a visage PAM file should succeed"
    assert_contains "$out" "Configured" "the run should report what it did"
    assert_file_contains "$tmp/pam.d/kde-face" 'pam_visage.so' "and should use visage's module"
    assert_file_not_contains "$tmp/pam.d/kde-face" 'pam_howdy.so' "without leaving howdy behind"
}

test_setup_refuses_unmanaged_existing_file() {
    local tmp out status before
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'
    : > "$tmp/security/pam_howdy.so"
    printf 'auth required pam_visage.so\n' > "$tmp/pam.d/kde-face"
    before="$(cat "$tmp/pam.d/kde-face")"

    out="$(run_setup "$tmp" --provider howdy 2>&1)"
    status=$?

    assert_status 1 "$status" "an unmanaged file using another provider must not be clobbered"
    assert_contains "$out" "Refusing to overwrite" "the refusal should be explicit"
    assert_eq "$before" "$(cat "$tmp/pam.d/kde-face")" "the file must remain untouched"
}

test_setup_accepts_unmanaged_matching_file() {
    local tmp out status before
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'
    : > "$tmp/security/pam_howdy.so"
    printf 'auth required pam_howdy.so\n' > "$tmp/pam.d/kde-face"
    before="$(cat "$tmp/pam.d/kde-face")"

    out="$(run_setup "$tmp" --provider howdy 2>&1)"
    status=$?

    assert_status 0 "$status" "a matching manual configuration is already usable"
    assert_contains "$out" "already configured" "and should be reported as such"
    assert_eq "$before" "$(cat "$tmp/pam.d/kde-face")" "without rewriting it"
}

test_setup_requires_provider_installed() {
    local tmp out status
    tmp="$(make_env)"
    : > "$tmp/security/pam_howdy.so"

    out="$(run_setup "$tmp" --provider howdy 2>&1)"
    status=$?

    assert_status 1 "$status" "a missing provider cannot be configured"
    assert_contains "$out" "howdy is not installed" "and the reason should name it"
}

test_setup_requires_pam_module() {
    local tmp out status
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'

    out="$(run_setup "$tmp" --provider howdy 2>&1)"
    status=$?

    assert_status 1 "$status" "a missing PAM module cannot be configured"
    assert_contains "$out" "pam_howdy.so was not found" "and the reason should name it"
}

test_lock_status_script_checks_provider_pam_and_kscreenlockerrc() {
    local tmp out
    tmp="$(make_env)"
    stub_bin "$tmp/bin" howdy 'exit 0'
    printf 'auth required pam_howdy.so max-tries=1\n' > "$tmp/pam.d/kde-face"
    mkdir -p "$tmp/config"
    cat > "$tmp/config/kscreenlockerrc" <<'EOF'
[Authenticators]
Face=true
EOF

    out="$(run_lock_status "$tmp" howdy)"
    assert_contains "$out" "PROVIDER=1" "the lock status should see the provider binary"
    assert_contains "$out" "PAM=1" "and the matching PAM module"
    assert_contains "$out" "FACE=1" "and the kscreenlocker face setting"

    out="$(run_lock_status "$tmp" visage)"
    assert_contains "$out" "PROVIDER=0" "a different provider is not installed"
    assert_contains "$out" "PAM=0" "and its PAM module is not configured"
}

run_tests
