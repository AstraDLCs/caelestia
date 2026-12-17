"""Startup ledger, unit and recovery checks."""

from __future__ import annotations

import time

from ..context import Context, crash_folders
from ..model import (
    CRASH_LOOP_COUNT,
    CRASH_LOOP_WINDOW_SECONDS,
    SAFE_MODE_AFTER,
    Outcome,
    auto_fix,
    crash_text,
    doctor_check,
    explicit_fix,
    format_when,
    manual_fix,
    plural,
    recovery_text,
)


@doctor_check("startup.unit", fix_kinds=("auto", "explicit", "manual"))
def check_startup_unit(ctx: Context) -> Outcome:
    props = ctx.unit_properties(ctx.unit)
    evidence = [f"unit: {ctx.unit}"]
    if props is None:
        unit_file = ctx.config_home / "systemd/user" / ctx.unit
        if unit_file.is_file():
            return Outcome(
                "ok",
                "Shell user unit is present",
                "The user manager is not available here; the unit file exists.",
                [f"unit file: {unit_file}"],
            )
        return Outcome(
            "error",
            "Shell user unit is missing",
            "No systemd user unit manages the shell.",
            [f"searched: {unit_file}"],
            manual_fix(
                "Reinstall the shell service",
                "caelestia install",
                ui="open_page",
                ui_target="updates",
            ),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    for key in ("LoadState", "UnitFileState", "ActiveState", "Result", "FragmentPath"):
        if props.get(key):
            evidence.append(f"{key}: {props[key]}")
    load = props.get("LoadState", "")
    unit_state = props.get("UnitFileState", "")
    active = props.get("ActiveState", "")

    if load == "not-found":
        return Outcome(
            "error",
            "Shell user unit is missing",
            "The caelestia-shell.service unit is not installed.",
            evidence,
            manual_fix(
                "Reinstall the shell service",
                "caelestia install",
                ui="open_page",
                ui_target="updates",
            ),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    if unit_state == "masked":
        return Outcome(
            "error",
            "Shell user unit is masked",
            "A masked unit cannot start until it is unmasked.",
            evidence,
            explicit_fix(
                "Unmask and enable the shell unit",
                "enable_unit",
                "systemctl --user unmask caelestia-shell.service && systemctl --user enable caelestia-shell.service",
                target=ctx.unit,
            ),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    if active == "failed":
        return Outcome(
            "warning",
            "Shell user unit is in a failed state",
            "systemd keeps the failure until it is reset; resetting is safe.",
            evidence,
            auto_fix(
                "Reset the failed unit state",
                "reset_failed_units",
                f"systemctl --user reset-failed {ctx.unit}",
                target=ctx.unit,
            ),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    if unit_state not in ("enabled", "enabled-runtime", "static", "indirect"):
        return Outcome(
            "warning",
            "Shell user unit is not enabled",
            "The shell will not start at login unless the unit is enabled.",
            evidence,
            explicit_fix(
                "Enable the shell unit",
                "enable_unit",
                "systemctl --user enable caelestia-shell.service",
                target=ctx.unit,
            ),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    if active in ("active", "activating", "reloading"):
        return Outcome("ok", "Shell user unit is active", f"State: {active}, {unit_state or 'unknown'}.", evidence)
    return Outcome(
        "ok",
        "Shell user unit is installed and enabled",
        f"State: {active or 'inactive'}, {unit_state or 'unknown'}.",
        evidence,
    )


@doctor_check("startup.ledger-failed-starts", fix_kinds=("explicit",))
def check_startup_ledger_failed_starts(ctx: Context) -> Outcome:
    line = ctx.state("shell-streak")
    if not line:
        return Outcome("ok", "No failed starts are recorded")
    parts = line.split("|", 1)
    try:
        count = int(parts[0])
    except ValueError:
        return Outcome("info", "Start record could not be read", f"Unexpected shell-streak line: {line}", [line])
    if count <= 0:
        return Outcome("ok", "No failed starts are recorded")
    first = format_when(parts[1]) if len(parts) > 1 and parts[1] else "unknown time"
    status = "error" if count >= SAFE_MODE_AFTER else "warning"
    return Outcome(
        status,
        plural(count, "failed start") + " in a row",
        f"The first of them was {first}.",
        [f"shell-streak: {line}", f"state: {ctx.health_dir}"],
        explicit_fix(
            "Clear the start record",
            "clear_record",
            "caelestia doctor --fix startup.ledger-failed-starts",
        ),
        docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
    )


@doctor_check("startup.safe-mode", fix_kinds=("explicit",))
def check_startup_safe_mode(ctx: Context) -> Outcome:
    flag = ctx.health_dir / "safe-mode"
    if not flag.exists():
        return Outcome("ok", "Plugins are loading normally")
    recovery = ctx.state("shell-recovery")
    kind = ""
    detail = ""
    if recovery:
        parts = recovery.split("|")
        kind = parts[0] if parts else ""
        detail = parts[1] if len(parts) > 1 else ""
    if kind:
        title, body = recovery_text(kind, detail)
    else:
        title, body = "Safe mode is on", "Plugins are paused for this session."
    return Outcome(
        "warning",
        title,
        body,
        [f"flag: {flag}", f"recovery: {recovery or 'none'}"],
        explicit_fix(
            "Turn plugins back on",
            "safe_mode_off",
            "caelestia safe-mode off",
        ),
    )


@doctor_check("startup.crash-loop", fix_kinds=("explicit",))
def check_startup_crash_loop(ctx: Context) -> Outcome:
    folders = crash_folders(ctx)
    if not folders:
        return Outcome("ok", "No native crash reports are present")
    cutoff = time.time() - CRASH_LOOP_WINDOW_SECONDS
    recent = [folder for stamp, folder in folders if stamp >= cutoff]
    if len(recent) >= CRASH_LOOP_COUNT and not ctx.is_safe_mode():
        return Outcome(
            "error",
            "The shell is crash-looping",
            f"{plural(len(recent), 'crash report')} in the last {CRASH_LOOP_WINDOW_SECONDS // 60} minutes.",
            [str(folder) for folder in recent[:5]],
            explicit_fix("Turn on safe mode", "safe_mode_on", "caelestia safe-mode on"),
        )
    if len(recent) >= CRASH_LOOP_COUNT:
        return Outcome(
            "info",
            "Recent native crashes found, safe mode is already on",
            f"{plural(len(recent), 'crash report')} in the last {CRASH_LOOP_WINDOW_SECONDS // 60} minutes.",
            [str(folder) for folder in recent[:5]],
        )
    return Outcome(
        "ok",
        "No recent crash loop",
        f"{plural(len(folders), 'crash report')} in total, none in the crash-loop window.",
        [str(folder) for _, folder in folders[:3]],
    )


@doctor_check("startup.last-crash", fix_kinds=("manual",))
def check_startup_last_crash(ctx: Context) -> Outcome:
    line = ctx.state("shell-crash")
    if not line:
        return Outcome("ok", "No crash recorded")
    parts = line.split("|", 3)
    epoch = parts[0] if parts else ""
    result = parts[1] if len(parts) > 1 else ""
    status = parts[2] if len(parts) > 2 else ""
    detail = parts[3] if len(parts) > 3 else ""
    text = crash_text(result, status)
    return Outcome(
        "info",
        "Last crash recorded",
        f"{text} at {format_when(epoch)}." + (f" {detail}" if detail else ""),
        [f"shell-crash: {line}"],
        manual_fix("Copy the crash report", "caelestia crash copy"),
    )


@doctor_check("startup.recovery", fix_kinds=("explicit",))
def check_startup_recovery(ctx: Context) -> Outcome:
    line = ctx.state("shell-recovery")
    if not line:
        return Outcome("ok", "No recovery is recorded")
    parts = line.split("|")
    kind = parts[0] if parts else ""
    detail = parts[1] if len(parts) > 1 else ""
    epoch = parts[2] if len(parts) > 2 else ""
    ack = parts[3] if len(parts) > 3 else "0"
    title, body = recovery_text(kind, detail)
    evidence = [f"shell-recovery: {line}", f"at: {format_when(epoch)}"]
    if ack == "1":
        return Outcome("ok", f"{title} (acknowledged)", body, evidence)
    return Outcome(
        "warning",
        title,
        body,
        evidence,
        explicit_fix("Mark the recovery notice as seen", "ack_recovery", "caelestia doctor --fix startup.recovery"),
    )
