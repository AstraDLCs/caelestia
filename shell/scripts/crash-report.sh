#!/usr/bin/env bash
# One markdown block describing the shell's last start, for a crash issue.
#
# The record shell-health.sh keeps says what happened; Quickshell's crash handler leaves the
# stack trace in its own cache folder; the journal has the end of the run. Nothing here is
# sent anywhere: it prints, and whoever ran it decides what to paste.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/shell-health.sh"

crash_report_version() {
    local file version=""
    file="$(shell_health_install_dir)/.current_version"
    if [ -r "$file" ]; then
        version="$(tr -d '[:space:]' < "$file" 2>/dev/null)"
    fi
    if [ -n "$version" ]; then
        printf 'v%s' "${version#v}"
    else
        printf 'unknown'
    fi
}

crash_report_recovery() {
    local line kind detail epoch ack
    line="$(shell_health_read shell-recovery)"
    [ -n "$line" ] || return 0
    IFS='|' read -r kind detail epoch ack <<< "$line"
    if [ -n "${detail:-}" ]; then
        printf '%s (%s) at %s' "$kind" "$detail" "$(shell_health_when "$epoch")"
    else
        printf '%s at %s' "$kind" "$(shell_health_when "$epoch")"
    fi
}

crash_report_crash() {
    local line epoch result status detail
    line="$(shell_health_read shell-crash)"
    [ -n "$line" ] || return 0
    IFS='|' read -r epoch result status detail <<< "$line"
    if [ -n "${detail:-}" ]; then
        printf '%s at %s - %s' "$(shell_health_crash_text "$result" "$status")" "$(shell_health_when "$epoch")" "$detail"
    else
        printf '%s at %s' "$(shell_health_crash_text "$result" "$status")" "$(shell_health_when "$epoch")"
    fi
}

# The newest crash folder the crash handler wrote, if it wrote one.
crash_report_folder() {
    shell_health_crashes 1 | cut -d'|' -f2-
}

# The short version of caelestia doctor: counts plus every warning or error. The full JSON
# stays in the report tool; this is what fits in an issue.
crash_report_doctor() {
    local script
    script="$(shell_health_config_dir)/scripts/shell-doctor.py"
    if [ ! -r "$script" ]; then
        printf 'not available\n'
        return 0
    fi
    if ! command -v python3 >/dev/null 2>&1; then
        printf 'python3 is not available\n'
        return 0
    fi
    python3 - "$script" <<'PY'
import json
import subprocess
import sys

try:
    result = subprocess.run(
        [sys.executable, sys.argv[1], "--json"],
        capture_output=True,
        text=True,
        timeout=20,
    )
    document = json.loads(result.stdout)
except Exception as exc:
    print(f"could not run the doctor: {exc}")
    raise SystemExit(0)

summary = document.get("summary", {})
print(
    f"{summary.get('error', 0)} errors, {summary.get('warning', 0)} warnings, "
    f"{summary.get('ok', 0)} ok, {summary.get('skipped', 0)} skipped"
)
for check in document.get("checks", []):
    if check.get("status") not in ("error", "warning"):
        continue
    detail = check.get("detail") or ""
    line = f"- {check.get('id')} [{check.get('status')}]: {check.get('title')}"
    if detail:
        line += f" ({detail})"
    print(line[:300])
PY
}

crash_report_distro() {
    if [ -r /etc/os-release ]; then
        # shellcheck source=/dev/null
        . /etc/os-release 2>/dev/null || true
        if [ -n "${PRETTY_NAME:-}" ]; then
            printf '%s' "$PRETTY_NAME"
            return 0
        fi
    fi
    printf 'unknown'
}

crash_report() {
    local folder
    folder="$(crash_report_folder)"

    printf '%s\n' '### Caelestia shell crash report' ''
    printf '%s\n' "- Version: $(crash_report_version) ($(shell_health_build))"
    printf '%s\n' "- Distro: $(crash_report_distro)"
    printf '%s\n' "- Kernel: $(uname -sr 2>/dev/null || printf 'unknown')"
    printf '%s\n' "- What the launcher changed: $(crash_report_recovery)"
    printf '%s\n' "- Last crash: $(crash_report_crash)"
    printf '%s\n' "- Plugins: $(crash_report_plugins)"
    printf '%s\n' "- Plugin load failures: ${CAELESTIA_REPORT_PLUGIN_FAILURES:-none}"
    printf '%s\n' "- Config issues: ${CAELESTIA_REPORT_CONFIG_ISSUES:-not checked}"

    printf '\n%s\n' '#### Doctor summary'
    printf '%s\n' '```'
    crash_report_doctor
    printf '%s\n' '```'

    if [ -n "$folder" ] && [ -r "$folder/report.txt" ]; then
        printf '\n%s\n' '#### Native crash report'
        printf '%s\n' '```'
        head -c 6000 "$folder/report.txt" 2>/dev/null || true
        printf '\n%s\n' '```'
    fi

    printf '\n%s\n' '#### Shell log tail'
    printf '%s\n' '```'
    if command -v journalctl >/dev/null 2>&1; then
        journalctl --user -u "$(shell_health_unit)" -n 60 --no-pager -o cat 2>/dev/null | tail -n 60 || true
    fi
    printf '%s\n' '```'
}

crash_report_plugins() {
    local dir="${CAELESTIA_PLUGINS_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/plugins}"
    local total=0 folder
    if [ -d "$dir" ]; then
        for folder in "$dir"/*/; do
            [ -d "$folder" ] || continue
            total=$((total + 1))
        done
    fi
    if [ -e "$(shell_health_dir)/safe-mode" ]; then
        printf 'safe mode, %s installed' "$total"
    else
        printf '%s installed' "$total"
    fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    crash_report
fi
