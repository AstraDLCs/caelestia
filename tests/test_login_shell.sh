#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TWEAKS="$REPO_ROOT/scripts/09-system-tweaks.sh"

eval "$(extract_function "$TWEAKS" login_shell_entry)"
eval "$(extract_function "$TWEAKS" tweak_default_shell)"

info() { :; }
warn() { printf 'warn: %s\n' "$*" >&2; }
ok() { :; }
skip() { printf 'skip: %s\n' "$*" >&2; }
fresh_install_only() { return 0; }
caelestia_sudo_quiet() { "$@"; }

setup_shell_env() {
    local dir="$1"
    mkdir -p "$dir/usr/bin" "$dir/bin" "$dir/home"
    printf '#!/bin/sh\nexit 0\n' > "$dir/usr/bin/zsh"
    chmod +x "$dir/usr/bin/zsh"
    # /usr/sbin is a symlink to /usr/bin on merged-usr systems, so command -v can report
    # /usr/sbin/zsh even though /etc/shells only lists /usr/bin/zsh.
    ln -s bin "$dir/usr/sbin"
    stub_bin "$dir/bin" getent "printf 'user:x:1000:1000::/home/user:/bin/bash\n'"
    stub_bin "$dir/bin" id "printf 'user\n'"
    stub_bin "$dir/bin" kwriteconfig6 "exit 0"
    stub_bin "$dir/bin" chsh "printf '%s\n' \"\$*\" >> '$dir/chsh.log'"
}

run_default_shell() {
    local dir="$1"
    (
        PATH="$dir/usr/sbin:$dir/usr/bin:$dir/bin:/usr/bin:/bin" \
        HOME="$dir/home" SHELL=/bin/bash CAELESTIA_FRESH_INSTALL=1 \
        CAELESTIA_SHELLS_FILE="$dir/shells" DEFAULT_SHELL=zsh \
            tweak_default_shell
    ) 2>&1
}

test_login_shell_uses_the_etc_shells_entry_instead_of_the_symlink() {
    local dir chsh_log
    dir="$(new_tmpdir)"
    setup_shell_env "$dir"
    printf '%s\n' '/bin/sh' "$dir/usr/bin/zsh" > "$dir/shells"

    run_default_shell "$dir" >/dev/null

    chsh_log="$(cat "$dir/chsh.log" 2>/dev/null || true)"
    assert_contains "$chsh_log" "-s $dir/usr/bin/zsh user" \
        "chsh must use the path literally listed in /etc/shells"
    assert_not_contains "$chsh_log" "/usr/sbin/zsh" \
        "pam_shells locks the account out when the passwd shell is not listed"
}

test_login_shell_is_left_alone_when_the_shell_is_not_listed() {
    local dir output
    dir="$(new_tmpdir)"
    setup_shell_env "$dir"
    printf '%s\n' '/bin/sh' > "$dir/shells"

    output="$(run_default_shell "$dir")"

    assert_file_missing "$dir/chsh.log"
    assert_contains "$output" "not listed in /etc/shells" \
        "the user should be told why their login shell was not changed"
}

run_tests
