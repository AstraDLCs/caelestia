#!/usr/bin/env bash
set -uo pipefail

state_dir() {
    printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
}

usage() {
    echo "usage: $(basename "$0") <staged|applying|deferred|failed|rollback|verified|unverified|clear>"
    exit 2
}

[ "$#" -eq 1 ] || usage
[ "${CAELESTIA_UPDATE_FIXTURE:-0}" = "1" ] || {
    echo "Set CAELESTIA_UPDATE_FIXTURE=1 to write updater state for a page fixture." >&2
    exit 1
}

dir="$(state_dir)"
mkdir -p "$dir"
now="$(date +%s)"

rm -f "$dir/progress"

case "$1" in
    staged)
        printf 'staged|v2.9.0|0|0\n' > "$dir/staged-update"
        ;;
    applying)
        printf '3|6|Building the shell|%s\n' "$now" > "$dir/progress"
        ;;
    deferred)
        printf 'v2.9.0|%s|later\n' "$((now + 3600))" > "$dir/deferral"
        ;;
    failed)
        printf 'failed|v2.9.0|1|0\n' > "$dir/last-update"
        ;;
    rollback)
        printf 'rolled-back|v2.9.0|1|1\n' > "$dir/last-update"
        ;;
    verified)
        printf 'ok|all|%s\n' "$now" > "$dir/verify"
        ;;
    unverified)
        printf 'failed|provenance|%s\n' "$now" > "$dir/verify"
        ;;
    clear)
        rm -f "$dir/staged-update" "$dir/progress" "$dir/deferral" "$dir/last-update" "$dir/verify"
        ;;
    *)
        usage
        ;;
esac

echo "fixture $1 written to $dir"
