#!/usr/bin/env bash
# suite: isolated
#
# Runs the config step for real in a throwaway bundle. It is the step that takes the
# pre-install snapshot, and the one the uninstaller reads back, so both the snapshot it
# leaves behind and the environment it survives matter.

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STEP="$REPO_ROOT/scripts/03-deploy-configs.sh"

# A bundle the step will accept: it refuses to run without dotfiles to deploy, so the
# tree carries one file where the dots would be, and the tools it shells out to are stubs.
make_bundle() {
    local root="$1" home="$2" bin="$3"
    mkdir -p "$root/scripts/lib" "$root/src/dots/.config" "$home/.config" "$bin"
    cp "$STEP" "$root/scripts/03-deploy-configs.sh"
    cp "$REPO_ROOT"/scripts/lib/*.sh "$root/scripts/lib/"
    printf 'dots\n' > "$root/src/dots/.config/marker"
    printf '[KDE]\nColorScheme=BreezeLight\n' > "$home/.config/kdeglobals"

    local command
    for command in kwriteconfig6 kreadconfig6 systemctl sudo getent pkexec \
                   update-desktop-database fc-cache kbuildsycoca6; do
        stub_bin "$bin" "$command" 'exit 0'
    done
}

run_step() {
    local root="$1" home="$2" bin="$3" fresh="$4"
    local -a opts=(-u BACKUP_DIR)
    if [[ "$fresh" == "1" ]]; then
        opts+=(CAELESTIA_FRESH_INSTALL=1)
    else
        opts+=(-u CAELESTIA_FRESH_INSTALL)
    fi

    env "${opts[@]}" \
        HOME="$home" \
        XDG_CONFIG_HOME="$home/.config" \
        XDG_CACHE_HOME="$home/.cache" \
        XDG_STATE_HOME="$home/.local/state" \
        BUNDLE_DIR="$root" \
        PATH="$bin:$PATH" \
        bash "$root/scripts/03-deploy-configs.sh" 2>&1
}

test_the_step_runs_with_no_backup_directory_handed_to_it() {
    local root home bin out status snapshot
    root="$(new_tmpdir)"
    home="$root/home"
    bin="$root/bin"
    make_bundle "$root/bundle" "$home" "$bin"

    out="$(run_step "$root/bundle" "$home" "$bin" 0)"
    status=$?

    assert_status 0 "$status" "the config step should not fail when no backup directory is exported"
    assert_not_contains "$out" "unbound variable" "nothing should be read before it is set"
    assert_contains "$out" "Config deployment complete" "and it should get all the way through"

    snapshot="$(find "$root/bundle/backups" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
    assert_ne "" "$snapshot" "the update should leave a snapshot of its own"
    assert_file_contains "$snapshot/.config/kdeglobals" "ColorScheme=BreezeLight" \
        "the KDE files the uninstaller restores are part of that snapshot"
}

# A snapshot taken after the install is not the desktop the user had before it, so the
# uninstaller has to be able to tell the two apart, and an update must not be mistaken for
# a fresh install's pre-install copy.
test_an_update_snapshot_is_marked_as_one() {
    local root home bin snapshot
    root="$(new_tmpdir)"
    home="$root/home"
    bin="$root/bin"
    make_bundle "$root/bundle" "$home" "$bin"

    run_step "$root/bundle" "$home" "$bin" 0 > /dev/null
    snapshot="$(find "$root/bundle/backups" -mindepth 1 -maxdepth 1 -type d | head -n 1)"

    assert_file_exists "$snapshot/update-backup"
    assert_file_missing "$snapshot/install-backup"
}

test_zsh_config_is_deployed_and_local_edits_are_kept() {
    local root home bin out
    root="$(new_tmpdir)"
    home="$root/home"
    bin="$root/bin"
    make_bundle "$root/bundle" "$home" "$bin"
    mkdir -p "$root/bundle/src/dots-extra/zsh" "$root/bundle/src/dots-extra/fish"
    printf '# caelestia zsh\n' > "$root/bundle/src/dots-extra/zsh/.zshrc"
    printf '# caelestia fish\n' > "$root/bundle/src/dots-extra/fish/config.fish"

    out="$(run_step "$root/bundle" "$home" "$bin" 0)"
    assert_status 0 $? "the config step should succeed"
    assert_file_contains "$home/.zshrc" "# caelestia zsh" \
        "zsh is the default shell, so its config is deployed to ~/.zshrc"
    assert_file_missing "$home/.config/fish/config.fish" \
        "the fish config is left out unless fish is the chosen shell"

    printf 'mine\n' >> "$home/.zshrc"
    run_step "$root/bundle" "$home" "$bin" 0 > /dev/null
    assert_contains "$(cat "$home/.zshrc")" "mine" \
        "a locally edited zshrc is preserved on the next deployment"
}

test_a_fresh_install_adds_to_the_snapshot_it_was_handed() {
    local root home bin shared out snapshots
    root="$(new_tmpdir)"
    home="$root/home"
    bin="$root/bin"
    shared="$root/install-backup"
    make_bundle "$root/bundle" "$home" "$bin"

    mkdir -p "$shared/.config" "$home/.cache/caelestia-kde"
    printf 'install\n' > "$shared/install-backup"
    printf '%s\n' "$shared" > "$home/.cache/caelestia-kde/backup-dir.txt"

    out="$(run_step "$root/bundle" "$home" "$bin" 1)"
    assert_contains "$out" "Config deployment complete" "a fresh install should still deploy its configs"
    assert_file_exists "$shared/previous_shell.txt" \
        "the step should write its record into the snapshot the install already took"
    assert_file_exists "$shared/install-backup" "which keeps saying it is the install's own"

    snapshots="$(find "$root/bundle/backups" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)"
    assert_eq "0" "$snapshots" "and no second snapshot is layered over it"
}

test_a_fresh_install_records_durable_state_that_an_update_keeps() {
    local root home bin shared durable
    root="$(new_tmpdir)"
    home="$root/home"
    bin="$root/bin"
    shared="$root/install-backup"
    durable="$home/.config/caelestia"
    make_bundle "$root/bundle" "$home" "$bin"

    mkdir -p "$shared/.config" "$home/.cache/caelestia-kde"
    printf 'install\n' > "$shared/install-backup"
    printf '%s\n' "$shared" > "$home/.cache/caelestia-kde/backup-dir.txt"

    run_step "$root/bundle" "$home" "$bin" 1 > /dev/null
    assert_file_exists "$durable/previous_shell.txt" \
        "the first install should record the previous shell outside the backup"
    assert_file_exists "$durable/konsole.state" \
        "and whether Konsole's files existed before it ran"

    printf '/usr/bin/zsh\n' > "$durable/previous_shell.txt"
    printf 'konsolerc=present\ndir=present\n' > "$durable/konsole.state"

    run_step "$root/bundle" "$home" "$bin" 0 > /dev/null
    assert_contains "$(cat "$durable/previous_shell.txt")" "/usr/bin/zsh" \
        "an update must not overwrite the shell the first install recorded"
    assert_contains "$(cat "$durable/konsole.state")" "konsolerc=present" \
        "an update must not overwrite the pre-install Konsole state"
}

run_tests
