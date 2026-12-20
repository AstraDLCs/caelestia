#!/usr/bin/env bash
# Diagnose unresolved dependencies in Caelestia's own installed QML modules.
# This deliberately doesn't rebuild or replace libraries: the source and package
# installations have different repair paths, and a partial repair can make things worse.
set -uo pipefail

command -v ldd >/dev/null 2>&1 || exit 0
missing=0
IFS=: read -r -a import_paths <<< "${QML2_IMPORT_PATH:-}"
for import_path in "${import_paths[@]}"; do
    module_dir="$import_path/Caelestia"
    [[ -d "$module_dir" ]] || continue
    while IFS= read -r -d '' module; do
        result="$(ldd "$module" 2>/dev/null || true)"
        unresolved="$(printf '%s\n' "$result" | grep -E '=>[[:space:]]+not found' || true)"
        [[ -n "$unresolved" ]] || continue
        if (( missing == 0 )); then
            printf 'Caelestia: installed QML modules have missing shared libraries.\n' >&2
            missing=1
        fi
        printf '  %s\n%s\n' "$module" "$unresolved" >&2
    done < <(find "$module_dir" -type f -name 'libcaelestia-*.so*' -print0 2>/dev/null)
done
if (( missing )); then
    printf '%s\n' 'Caelestia: update or rebuild your installed Caelestia package against the current system libraries.' >&2
    printf '%s\n' 'Run: journalctl --user -u caelestia-shell.service -b --no-pager' >&2
    marker="${XDG_RUNTIME_DIR:-}/caelestia-missing-libraries-notified"
    if [[ -n "${XDG_RUNTIME_DIR:-}" && ! -e "$marker" ]] && command -v notify-send >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then
        if timeout 2s notify-send -a Caelestia -u critical 'Caelestia cannot load a library' \
            'A system library is missing. Check the Caelestia shell journal for details.' 2>/dev/null; then
            : > "$marker" 2>/dev/null || true
        fi
    fi
    exit 1
fi
if [[ -n "${XDG_RUNTIME_DIR:-}" ]]; then
    rm -f -- "$XDG_RUNTIME_DIR/caelestia-missing-libraries-notified" 2>/dev/null || true
fi
