#!/usr/bin/env bash
# Content checksum for a deployed config, shared by the deploy step that writes the stamp
# and the uninstaller that reads it back.
if [[ -z "${CAELESTIA_CHECKSUM_SOURCED:-}" ]]; then
CAELESTIA_CHECKSUM_SOURCED=1

config_checksum() {
    local path="$1"

    if [[ ! -e "$path" ]]; then
        printf 'missing\n'
        return
    fi

    if [[ -d "$path" ]]; then
        (
            cd "$path" || exit 1
            find . -type f -print0 | sort -z | while IFS= read -r -d '' file; do
                sha256sum "$file"
            done
        ) | sha256sum | awk '{print $1}'
    else
        sha256sum "$path" | awk '{print $1}'
    fi
}

fi
