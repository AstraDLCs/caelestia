#!/usr/bin/env bash
# Run the Drawing pack adoption helper after skwd-wall-hook updates the config.
set -euo pipefail

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user enable --now skwd-walld.service >/dev/null 2>&1 || true
fi

ADOPT_SCRIPT=""
for candidate in \
    "${SCRIPTS_DIR:-}/adopt-skwd-drawing-pack.sh" \
    "$HOME/.config/quickshell/caelestia/scripts/adopt-skwd-drawing-pack.sh" \
    "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." 2>/dev/null && pwd)/scripts/adopt-skwd-drawing-pack.sh"; do
    if [[ -f "$candidate" ]]; then
        ADOPT_SCRIPT="$candidate"
        break
    fi
done
adopt_rc=0
if [[ -n "$ADOPT_SCRIPT" ]]; then
    bash "$ADOPT_SCRIPT" || adopt_rc=$?
fi
if [[ "$adopt_rc" -eq 2 ]]; then
    exit 2
fi
exit 0
