#!/bin/sh

provider=howdy
case "${1:-}" in
    visage) provider=visage ;;
esac

provider_available=0
if command -v "$provider" >/dev/null 2>&1; then
    provider_available=1
fi

module="pam_${provider}.so"
if [ -n "${CAELESTIA_FACE_PAM_FILES:-}" ]; then
    set -f
    set -- $CAELESTIA_FACE_PAM_FILES
else
    set -- /etc/pam.d/kde-face /usr/lib/pam.d/kde-face /usr/lib64/pam.d/kde-face
fi

pam_available=0
for file in "$@"; do
    if [ -f "$file" ] &&
        grep -Eq "^[[:space:]]*auth[[:space:]].*${module}([[:space:]]|$)" "$file" 2>/dev/null; then
        pam_available=1
        break
    fi
done

face_enabled=0
config="${XDG_CONFIG_HOME:-$HOME/.config}/kscreenlockerrc"
if [ -f "$config" ]; then
    value="$(awk '
        /^[[:space:]]*\[/ {
            section = $0
            gsub(/^[[:space:]]*\[|\][[:space:]]*$/, "", section)
            next
        }
        section == "Authenticators" && tolower($0) ~ /^[[:space:]]*face[[:space:]]*=/ {
            sub(/^[^=]*=[[:space:]]*/, "")
            gsub(/[[:space:]]*$/, "")
            print tolower($0)
            exit
        }' "$config" 2>/dev/null)"
    case "$value" in
        true|1) face_enabled=1 ;;
    esac
fi

printf 'PROVIDER=%s\n' "$provider_available"
printf 'PAM=%s\n' "$pam_available"
printf 'FACE=%s\n' "$face_enabled"
