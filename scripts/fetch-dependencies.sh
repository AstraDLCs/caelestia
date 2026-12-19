#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/pinned-source.sh"

M3SHAPES_REV="$(<"$SCRIPT_DIR/m3shapes-revision")"
M3SHAPES_URL="https://github.com/soramanew/m3shapes.git"
ROUNDED_CORNERS_REV="$(<"$SCRIPT_DIR/kde-rounded-corners-revision")"
ROUNDED_CORNERS_URL="https://github.com/matinlotfali/KDE-Rounded-Corners.git"

M3SHAPES_DEST="$(fetch_pinned_git_source m3shapes "$M3SHAPES_URL" "$M3SHAPES_REV")" || exit 1
fetch_pinned_git_source kde-rounded-corners "$ROUNDED_CORNERS_URL" "$ROUNDED_CORNERS_REV" >/dev/null || exit 1
printf '%s\n' "$M3SHAPES_DEST"
