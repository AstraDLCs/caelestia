#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${BUNDLE_DIR:-}" ]]; then
    source "$BUNDLE_DIR/scripts/lib/privileges.sh"
else
    __caelestia_lib_dir="${BASH_SOURCE[0]%/*}"
    [[ "$__caelestia_lib_dir" != "${BASH_SOURCE[0]}" ]] || __caelestia_lib_dir="."
    source "$__caelestia_lib_dir/lib/privileges.sh"
    unset __caelestia_lib_dir
fi
source "$(dirname "${BASH_SOURCE[0]}")/lib/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/packages.sh"

BUNDLE_DIR="${BUNDLE_DIR:?BUNDLE_DIR not set}"
export BUNDLE_DIR

export PACKAGE_GROUP="all"

packages_script="$BUNDLE_DIR/installer/distro/$BASE_DISTRO/packages.sh"
if [[ ! -f "$packages_script" ]]; then
    die "No package list for '$BASE_DISTRO' (expected arch, fedora or debian)"
fi

caelestia_run_trusted_script "$packages_script"
