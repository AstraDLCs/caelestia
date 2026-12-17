"""User service checks."""

from __future__ import annotations

import re

from ..context import Context
from ..model import Outcome, auto_fix, doctor_check, explicit_fix, manual_fix, plural


@doctor_check("services.failed-units", fix_kinds=("auto",))
def check_services_failed_units(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    result = ctx.systemctl("--failed", "--no-legend", "--plain")
    if result.returncode != 0:
        return Outcome("skipped", "Failed units could not be listed", result.stderr.strip())
    units: list[str] = []
    evidence: list[str] = []
    for line in result.stdout.splitlines():
        parts = line.split()
        if not parts:
            continue
        unit = parts[0]
        if unit == ctx.unit:
            continue
        if not re.match(r"^(caelestia|cliphist|ydotoold|qs-kwin-bridge|kde-material-you-colors)", unit):
            continue
        units.append(unit)
        evidence.append(line.strip()[:180])
    if not units:
        return Outcome("ok", "No Caelestia-related user units have failed")
    return Outcome(
        "warning",
        plural(len(units), "Caelestia-related user unit") + " failed",
        ", ".join(units),
        evidence,
        auto_fix(
            "Reset the failed state",
            "reset_failed_units",
            "caelestia doctor --fix services.failed-units",
            target=",".join(units),
        ),
    )


@doctor_check("services.cliphist", fix_kinds=("explicit", "manual"))
def check_services_cliphist(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    properties = ctx.unit_properties("cliphist.service")
    if properties is None:
        return Outcome("skipped", "Clipboard history service state could not be read")
    if properties.get("LoadState") == "not-found":
        if ctx.which("cliphist") or ctx.which("wl-paste"):
            return Outcome(
                "warning",
                "Clipboard history service is not installed",
                "Clipboard history tools are present, but cliphist.service is missing.",
                ["cliphist.service: not found"],
                manual_fix(
                    "Reinstall the shell services",
                    "caelestia install",
                    ui="open_page",
                    ui_target="updates",
                ),
                docs="docs/TROUBLESHOOTING.md#39-copypaste-crashes-krita-or-inkscape-cliphistservice",
            )
        return Outcome("ok", "Clipboard history service is not installed")
    active = properties.get("ActiveState", "")
    if active == "active":
        return Outcome("ok", "Clipboard history service is running")
    return Outcome(
        "warning",
        "Clipboard history service is not running",
        f"cliphist.service is {active or 'inactive'}.",
        [f"ActiveState: {active or 'unknown'}", f"UnitFileState: {properties.get('UnitFileState', 'unknown')}"],
        explicit_fix(
            "Start clipboard history",
            "enable_start_service",
            "caelestia doctor --fix services.cliphist",
            target="cliphist.service",
        ),
        docs="docs/TROUBLESHOOTING.md#39-copypaste-crashes-krita-or-inkscape-cliphistservice",
    )


@doctor_check("services.ydotoold")
def check_services_ydotoold(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    properties = ctx.unit_properties("ydotoold.service")
    if properties is None:
        return Outcome("skipped", "ydotoold service state could not be read")
    installed = properties.get("LoadState") != "not-found"
    ydotool = ctx.which("ydotool") is not None
    if not installed and not ydotool:
        return Outcome("ok", "ydotool is not installed")
    if not installed:
        return Outcome(
            "info",
            "ydotoold service is not installed",
            "ydotool is installed for the on-screen keyboard, but its daemon unit is missing.",
            ["ydotoold.service: not found"],
        )
    active = properties.get("ActiveState", "")
    if active == "active":
        return Outcome("ok", "ydotoold is running")
    return Outcome(
        "info",
        "ydotoold is not running",
        f"ydotoold.service is {active or 'inactive'}; the optional on-screen keyboard cannot type.",
        [f"ActiveState: {active or 'unknown'}", f"UnitFileState: {properties.get('UnitFileState', 'unknown')}"],
        docs="docs/TROUBLESHOOTING.md#73-ydotoold-on-screen-keyboard",
    )


@doctor_check("services.update-checker", fix_kinds=("explicit",))
def check_services_update_checker(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    properties = ctx.unit_properties("caelestia-update-checker.timer")
    if properties is None:
        return Outcome("skipped", "Update checker timer state could not be read")
    if properties.get("LoadState") == "not-found":
        return Outcome("info", "Update checker timer is not installed", "The shell can still check for updates on its own.")
    active = properties.get("ActiveState", "")
    if active == "active":
        return Outcome("ok", "Update checker timer is active")
    return Outcome(
        "warning",
        "Update checker timer is not active",
        f"caelestia-update-checker.timer is {active or 'inactive'}.",
        [f"ActiveState: {active or 'unknown'}", f"UnitFileState: {properties.get('UnitFileState', 'unknown')}"],
        explicit_fix(
            "Enable the update checker",
            "enable_unit",
            "caelestia doctor --fix services.update-checker",
            target="caelestia-update-checker.timer",
        ),
    )
