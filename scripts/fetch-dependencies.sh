#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/pinned-source.sh"

M3SHAPES_REV="$(<"$SCRIPT_DIR/m3shapes-revision")"
M3SHAPES_URL="https://github.com/soramanew/m3shapes.git"
ROUNDED_CORNERS_URL="https://github.com/matinlotfali/KDE-Rounded-Corners.git"

M3SHAPES_DEST="$(fetch_pinned_git_source m3shapes "$M3SHAPES_URL" "$M3SHAPES_REV")" || exit 1

# The shell build itself does not need the KWin effect; only the install step does.
# Fetch it when possible, but never fail the shell dependency step if it is skipped
# or unavailable — the installer falls back to leaving the effect off.
if [[ "${CAELESTIA_FETCH_KWIN_EFFECTS:-1}" == "0" ]]; then
    printf 'Skipping KDE-Rounded-Corners fetch (CAELESTIA_FETCH_KWIN_EFFECTS=0)\n' >&2
elif [[ -f "$SCRIPT_DIR/kde-rounded-corners-revision" ]]; then
    ROUNDED_CORNERS_REV="$(<"$SCRIPT_DIR/kde-rounded-corners-revision")"
    if ! fetch_pinned_git_source kde-rounded-corners "$ROUNDED_CORNERS_URL" "$ROUNDED_CORNERS_REV" >/dev/null; then
        printf 'Warning: could not fetch KDE-Rounded-Corners; the rounded corners effect will be skipped if it is unavailable at install time.\n' >&2
    fi
fi
printf '%s\n' "$M3SHAPES_DEST"
