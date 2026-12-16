#!/bin/bash
set -euo pipefail

PAM_FILE="/etc/pam.d/kde-face"
VENDOR_FILES="/usr/lib/pam.d/kde-face /usr/lib64/pam.d/kde-face"
SECURITY_DIRS="/usr/lib/security /lib/security /usr/lib64/security /usr/lib/x86_64-linux-gnu/security /usr/lib/aarch64-linux-gnu/security"
if [[ "$EUID" -ne 0 ]]; then
    PAM_FILE="${CAELESTIA_FACE_PAM_FILE:-$PAM_FILE}"
    VENDOR_FILES="${CAELESTIA_FACE_PAM_VENDOR_FILES:-$VENDOR_FILES}"
    SECURITY_DIRS="${CAELESTIA_FACE_PAM_SECURITY_DIRS:-$SECURITY_DIRS}"
fi
MARKER="# Managed by Caelestia face authentication setup."

usage() {
    echo "Usage: face_auth_setup.sh --status"
    echo "       face_auth_setup.sh --provider howdy|visage"
}

provider_module() {
    case "$1" in
        howdy) printf '%s\n' pam_howdy.so ;;
        visage) printf '%s\n' pam_visage.so ;;
        *) return 1 ;;
    esac
}

provider_line() {
    case "$1" in
        howdy) printf '%s\n' 'auth    required    pam_howdy.so' ;;
        visage) printf '%s\n' 'auth    required    pam_visage.so' ;;
        *) return 1 ;;
    esac
}

provider_installed() {
    command -v "$1" >/dev/null 2>&1
}

module_found() {
    local module="$1" dir
    for dir in $SECURITY_DIRS; do
        if [[ -f "$dir/$module" ]]; then
            return 0
        fi
    done
    return 1
}

pam_source() {
    if [[ -f "$PAM_FILE" ]]; then
        printf '%s\n' "$PAM_FILE"
        return 0
    fi
    local file
    for file in $VENDOR_FILES; do
        if [[ -f "$file" ]]; then
            printf '%s\n' "$file"
            return 0
        fi
    done
    return 1
}

pam_provider_of() {
    local file="$1"
    if [[ -z "$file" || ! -f "$file" ]]; then
        printf '%s\n' missing
        return 0
    fi
    if grep -Eq '^[[:space:]]*auth[[:space:]].*pam_howdy\.so([[:space:]]|$)' "$file" 2>/dev/null; then
        printf '%s\n' howdy
    elif grep -Eq '^[[:space:]]*auth[[:space:]].*pam_visage\.so([[:space:]]|$)' "$file" 2>/dev/null; then
        printf '%s\n' visage
    else
        printf '%s\n' other
    fi
}

pam_managed() {
    local file="$1"
    [[ -n "$file" && -f "$file" ]] || return 1
    grep -Fqx "$MARKER" "$file" 2>/dev/null
}

face_enabled_in_kscreenlocker() {
    local config="${XDG_CONFIG_HOME:-$HOME/.config}/kscreenlockerrc" value
    [[ -f "$config" ]] || return 1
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
        true|1) return 0 ;;
    esac
    return 1
}

report_status() {
    local howdy_state=missing visage_state=missing pam_file="" pam_state=missing managed=no face_state=no

    if provider_installed howdy; then
        howdy_state=installed
    fi
    if provider_installed visage; then
        visage_state=installed
    fi
    if pam_file="$(pam_source)"; then
        pam_state="$(pam_provider_of "$pam_file")"
        if pam_managed "$pam_file"; then
            managed=yes
        fi
    fi
    if face_enabled_in_kscreenlocker; then
        face_state=yes
    fi

    printf 'HOWDY=%s\n' "$howdy_state"
    printf 'VISAGE=%s\n' "$visage_state"
    printf 'PAM=%s\n' "$pam_state"
    printf 'PAM_MANAGED=%s\n' "$managed"
    printf 'FACE=%s\n' "$face_state"
}

setup_provider() {
    local provider="$1" module line target="$PAM_FILE" existing vendor tmp parent

    module="$(provider_module "$provider")" || {
        echo "Unknown face authentication provider: $provider" >&2
        return 2
    }
    line="$(provider_line "$provider")"

    if ! provider_installed "$provider"; then
        echo "$provider is not installed. Install it and try again." >&2
        return 1
    fi
    if ! module_found "$module"; then
        echo "$module was not found in the system PAM module directories." >&2
        return 1
    fi
    if [[ "$EUID" -ne 0 && "$target" == /etc/pam.d/* ]]; then
        echo "Changing PAM configuration needs root: run this through pkexec or sudo." >&2
        return 1
    fi

    if [[ -f "$target" ]]; then
        existing="$(pam_provider_of "$target")"
        if [[ "$existing" == "$provider" ]]; then
            echo "Face authentication is already configured for $provider."
            return 0
        fi
        if ! pam_managed "$target"; then
            echo "Refusing to overwrite $target: it is not managed by Caelestia and uses $existing." >&2
            return 1
        fi
    else
        for vendor in $VENDOR_FILES; do
            if [[ -f "$vendor" && "$(pam_provider_of "$vendor")" == "$provider" ]]; then
                echo "Face authentication is already configured for $provider at $vendor."
                return 0
            fi
        done
    fi

    parent="$(dirname -- "$target")"
    mkdir -p -- "$parent" 2>/dev/null || {
        echo "Cannot create $parent for the PAM service." >&2
        return 1
    }
    tmp="$(mktemp -- "$parent/.kde-face.XXXXXX")" || {
        echo "Cannot write to $parent; root privileges are required." >&2
        return 1
    }
    trap 'rm -f -- "$tmp"' EXIT
    printf '#%%PAM-1.0\n%s\n%s\n' "$MARKER" "$line" > "$tmp"
    chmod 0644 -- "$tmp"
    if [[ "$EUID" -eq 0 ]]; then
        chown root:root -- "$tmp" 2>/dev/null || true
    fi
    mv -f -- "$tmp" "$target"
    trap - EXIT
    echo "Configured $target for $provider."
}

STATUS_ONLY=0
PROVIDER=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --status)
            STATUS_ONLY=1
            shift
            ;;
        --provider)
            if [[ $# -lt 2 ]]; then
                echo "--provider needs a value" >&2
                usage >&2
                exit 2
            fi
            PROVIDER="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [[ "$STATUS_ONLY" -eq 1 ]]; then
    report_status
    exit 0
fi

if [[ -z "$PROVIDER" ]]; then
    usage >&2
    exit 2
fi

case "$PROVIDER" in
    howdy|visage) ;;
    *)
        echo "Unknown face authentication provider: $PROVIDER" >&2
        exit 2
        ;;
esac

setup_provider "$PROVIDER"
