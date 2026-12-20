#!/usr/bin/env bash
if [[ -z "${CAELESTIA_PANELS_SOURCED:-}" ]]; then
CAELESTIA_PANELS_SOURCED=1

stock_panel_script() {
    cat <<'JS'
if (panels().length === 0) {
    var panel = new Panel;
    panel.alignment = 'center';
    panel.location = 'bottom';
    panel.hiding = 'dodgewindows';
    panel.height = 48;
    panel.addWidget('org.kde.plasma.kickoff');
    panel.addWidget('org.kde.plasma.icontasks');
    panel.addWidget('org.kde.plasma.systemtray');
    panel.addWidget('org.kde.plasma.digitalclock');
}
JS
}

ensure_plasma_panel() {
    local qdbus_bin i

    qdbus_bin="$(command -v qdbus6 || command -v qdbus || true)"
    if [[ -z "$qdbus_bin" ]]; then
        skip "No qdbus found - cannot check for a default panel"
        return 0
    fi
    if ! pgrep -x plasmashell >/dev/null 2>&1; then
        skip "plasmashell is not running - cannot check for a default panel"
        return 0
    fi

    for i in {1..20}; do
        if "$qdbus_bin" org.kde.plasmashell /PlasmaShell evaluateScript "$(stock_panel_script)" 2>/dev/null; then
            ok "Confirmed the Plasma desktop has a panel"
            return 0
        fi
        sleep 0.5
    done

    warn "Could not add a default panel. Add one via Edit Mode if the desktop is empty."
}
fi
