"""Session and shell-process environment checks."""

from __future__ import annotations

import os
import shlex
import stat
from pathlib import Path

from ..context import Context, default_qml_import_paths
from ..model import Outcome, auto_fix, doctor_check, explicit_fix, manual_fix


def _shell_env_or_current(ctx: Context) -> tuple[dict[str, str], bool]:
    env = ctx.shell_environ()
    if env is not None:
        return env, True
    return ctx.env, False


@doctor_check("env.shell-process", fix_kinds=("explicit",))
def check_env_shell_process(ctx: Context) -> Outcome:
    env = ctx.shell_environ()
    if env is None:
        return Outcome("skipped", "The shell is not running", "The running shell's environment is unavailable.")
    evidence: list[str] = []
    problems: list[str] = []
    config_value = env.get("CAELESTIA_SHELL_CONFIG", "")
    evidence.append(f"CAELESTIA_SHELL_CONFIG: {config_value or '(unset)'}")
    if not config_value:
        problems.append("CAELESTIA_SHELL_CONFIG is not set for the shell process")
    elif Path(config_value) != ctx.shell_config:
        problems.append(f"the shell uses {config_value}, this check expected {ctx.shell_config}")
    import_value = env.get("QML2_IMPORT_PATH", "")
    evidence.append(f"QML2_IMPORT_PATH: {import_value or '(unset)'}")
    import_parts = import_value.split(":")
    if not any(str(path) in import_parts for path in default_qml_import_paths(ctx)):
        problems.append("QML2_IMPORT_PATH does not include the Caelestia QML module path")
    evidence.append(f"QSG_RENDER_LOOP: {env.get('QSG_RENDER_LOOP', '(unset)')}")
    if problems:
        return Outcome(
            "warning",
            "The shell environment differs from the expected setup",
            problems[0],
            evidence + [f"problem: {item}" for item in problems],
            explicit_fix(
                "Restart the shell through systemd",
                "restart_shell",
                "systemctl --user restart caelestia-shell.service",
            ),
        )
    return Outcome("ok", "The shell environment is configured correctly", evidence=evidence)


@doctor_check("env.runtime-dir", fix_kinds=("auto", "manual"))
def check_env_runtime_dir(ctx: Context) -> Outcome:
    runtime = ctx.runtime_dir()
    if runtime is None:
        fallback = ctx.fallback_runtime_dir()
        evidence = [f"fallback: {fallback}"]
        try:
            info = fallback.stat()
        except OSError:
            return Outcome(
                "warning",
                "XDG_RUNTIME_DIR is not set",
                "The shell falls back to a private directory inside its state directory.",
                evidence,
                auto_fix(
                    "Create the runtime fallback directory",
                    "create_runtime_fallback",
                    f"install -d -m 700 {shlex.quote(str(fallback))}",
                ),
            )
        if not fallback.is_dir() or info.st_uid != os.getuid():
            return Outcome(
                "error",
                "The runtime fallback is not usable",
                f"{fallback} is not a private directory owned by the current user.",
                evidence,
                manual_fix(
                    "Inspect the runtime fallback",
                    f"ls -ld {shlex.quote(str(fallback))}",
                    ui="open_folder",
                    ui_target=str(fallback.parent),
                ),
            )
        if info.st_mode & 0o077:
            return Outcome(
                "warning",
                "The runtime fallback permissions are too open",
                f"The directory should be private (700), not {stat.filemode(info.st_mode)}.",
                evidence,
                auto_fix(
                    "Restrict the runtime fallback directory",
                    "chmod_runtime_dir",
                    f"chmod 700 {shlex.quote(str(fallback))}",
                    target=str(fallback),
                ),
            )
        return Outcome(
            "ok",
            "Using the state-directory runtime fallback",
            "XDG_RUNTIME_DIR is not set; the shell's private fallback directory is ready.",
            evidence,
        )
    evidence = [f"path: {runtime}"]
    try:
        info = runtime.stat()
    except OSError:
        return Outcome(
            "warning",
            "XDG_RUNTIME_DIR does not exist",
            f"{runtime} is not a directory; log out and back in to restore it.",
            evidence,
            manual_fix("Log out and back in", "loginctl terminate-user \"$USER\""),
        )
    uid = os.getuid()
    evidence.append(f"owner: {info.st_uid}")
    evidence.append(f"mode: {stat.filemode(info.st_mode)}")
    if not runtime.is_dir() or info.st_uid != uid:
        return Outcome(
            "error",
            "XDG_RUNTIME_DIR is owned by another user",
            f"{runtime} is not a private directory owned by uid {uid}.",
            evidence,
            manual_fix(
                "Inspect the runtime directory",
                f"ls -ld {shlex.quote(str(runtime))}",
                ui="open_folder",
                ui_target=str(runtime.parent),
            ),
        )
    if info.st_mode & 0o077:
        return Outcome(
            "warning",
            "XDG_RUNTIME_DIR permissions are too open",
            f"The directory should be private (700), not {stat.filemode(info.st_mode)}.",
            evidence,
            auto_fix(
                "Restrict the runtime directory to the current user",
                "chmod_runtime_dir",
                f"chmod 700 {shlex.quote(str(runtime))}",
                target=str(runtime),
            ),
        )
    return Outcome("ok", "XDG_RUNTIME_DIR is ready", evidence=evidence)


@doctor_check("env.legacy-safe-mode", fix_kinds=("auto", "manual"))
def check_env_legacy_safe_mode(ctx: Context) -> Outcome:
    if ctx.is_safe_mode():
        return Outcome("ok", "Safe mode is recorded", "The safe-mode flag is present.")
    locations: list[str] = []
    shell_env = ctx.shell_environ()
    if shell_env is not None and shell_env.get("CAELESTIA_SAFE_MODE") == "1":
        locations.append("shell process environment")
    if ctx.env.get("CAELESTIA_SAFE_MODE") == "1":
        locations.append("current environment")
    systemctl = ctx.which("systemctl")
    if systemctl:
        result = ctx.systemctl("show-environment")
        if result.returncode == 0:
            for line in result.stdout.splitlines():
                if line.strip() == "CAELESTIA_SAFE_MODE=1":
                    locations.append("systemd user manager environment")
                    break
    if not locations:
        return Outcome("ok", "CAELESTIA_SAFE_MODE is not left behind")
    if systemctl:
        fix = auto_fix(
            "Unset the stale variable",
            "unset_legacy_safe_mode",
            "systemctl --user unset-environment CAELESTIA_SAFE_MODE",
        )
    else:
        fix = manual_fix(
            "Remove the variable from your environment",
            "unset CAELESTIA_SAFE_MODE",
        )
    return Outcome(
        "warning",
        "A stale CAELESTIA_SAFE_MODE keeps plugins off",
        "Safe mode is not recorded, but the variable is still exported. Remove it from your "
        "environment files so plugins load again.",
        locations,
        fix,
    )


@doctor_check("env.hyprland", fix_kinds=("manual",))
def check_env_hyprland(ctx: Context) -> Outcome:
    env, from_shell = _shell_env_or_current(ctx)
    value = env.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    if not value:
        return Outcome("ok", "No Hyprland session leaks into the shell")
    source = "the shell process" if from_shell else "the current environment"
    return Outcome(
        "warning",
        "HYPRLAND_INSTANCE_SIGNATURE is set on KDE",
        f"It is set in {source}; Quickshell will probe for a Hyprland socket that is not there.",
        [f"HYPRLAND_INSTANCE_SIGNATURE={value}"],
        manual_fix(
            "Unset the variable and restart the shell",
            "systemctl --user unset-environment HYPRLAND_INSTANCE_SIGNATURE && "
            "systemctl --user restart caelestia-shell.service",
        ),
    )


MANGOHUD_FIX = (
    "mkdir -p ~/.config/systemd/user/caelestia-shell.service.d && "
    "printf '[Service]\\nEnvironment=DISABLE_MANGOHUD=1\\n' > "
    "~/.config/systemd/user/caelestia-shell.service.d/no-mangohud.conf && "
    "systemctl --user daemon-reload && systemctl --user restart caelestia-shell.service"
)
MANGOHUD_DOCS = (
    "docs/TROUBLESHOOTING.md#333-shell-crash-loops-when-mangohud-is-enabled-session-wide-940"
)


@doctor_check("env.mangohud", fix_kinds=("manual",))
def check_env_mangohud(ctx: Context) -> Outcome:
    shell_env, from_shell = _shell_env_or_current(ctx)
    evidence: list[str] = [f"source: {'shell process' if from_shell else 'current environment'}"]
    mangohud = shell_env.get("MANGOHUD", "")
    preload = shell_env.get("LD_PRELOAD", "")
    injected = (mangohud not in ("", "0")) or ("mangohud" in preload.lower())
    if mangohud not in ("", "0"):
        evidence.append(f"MANGOHUD={mangohud}")
    if "mangohud" in preload.lower():
        evidence.append("LD_PRELOAD contains mangohud")
    evidence.append(f"DISABLE_MANGOHUD: {shell_env.get('DISABLE_MANGOHUD', '(unset)')}")
    unit_paths = [ctx.config_home / "systemd/user" / ctx.unit]
    if ctx.which("systemctl"):
        result = ctx.systemctl("show", ctx.unit, "--property=FragmentPath")
        for line in result.stdout.splitlines():
            if line.startswith("FragmentPath=") and line.split("=", 1)[1]:
                candidate = Path(line.split("=", 1)[1])
                if candidate not in unit_paths:
                    unit_paths.append(candidate)
    guard_in_unit = False
    unit_content = ""
    for path in unit_paths:
        content = ctx.read(path)
        if content:
            unit_content = content
            evidence.append(f"unit: {path}")
            guard_in_unit = "DISABLE_MANGOHUD=1" in content
            break
    if from_shell and injected and shell_env.get("DISABLE_MANGOHUD") != "1":
        return Outcome(
            "error",
            "MangoHud is injected into the shell",
            "MangoHud is a known cause of shell crash loops on KDE. Start the shell with "
            "DISABLE_MANGOHUD=1.",
            evidence,
            manual_fix(
                "Disable MangoHud for the shell",
                MANGOHUD_FIX,
                ui="open_folder",
                ui_target=str(ctx.config_home / "systemd/user"),
            ),
            docs=MANGOHUD_DOCS,
        )
    if unit_content and not guard_in_unit:
        return Outcome(
            "warning",
            "The shell unit is missing the MangoHud guard",
            "A session-wide MangoHud setup can inject itself into the shell and crash-loop it.",
            evidence,
            manual_fix(
                "Add the MangoHud guard",
                MANGOHUD_FIX,
                ui="open_folder",
                ui_target=str(ctx.config_home / "systemd/user"),
            ),
            docs=MANGOHUD_DOCS,
        )
    return Outcome("ok", "MangoHud is not injected into the shell", evidence=evidence)


@doctor_check("env.session", fix_kinds=())
def check_env_session(ctx: Context) -> Outcome:
    shell_env = ctx.shell_environ()
    env = shell_env if shell_env is not None else ctx.env
    wayland_display = env.get("WAYLAND_DISPLAY", "")
    session_type = env.get("XDG_SESSION_TYPE", "")
    desktop = f"{env.get('XDG_CURRENT_DESKTOP', '')} {env.get('XDG_SESSION_DESKTOP', '')}".strip()
    if shell_env is None and not wayland_display and not session_type:
        return Outcome("skipped", "Not running in a graphical session", "Session variables are unavailable here.")
    evidence = [
        f"XDG_SESSION_TYPE: {session_type or '(unset)'}",
        f"WAYLAND_DISPLAY: {wayland_display or '(unset)'}",
        f"desktop: {desktop or '(unset)'}",
    ]
    problems: list[str] = []
    errors: list[str] = []
    if session_type and session_type.lower() != "wayland":
        errors.append(f"the session type is {session_type}, not wayland")
    if not wayland_display:
        problems.append("Wayland is not detected")
    if desktop and "kde" not in desktop.lower():
        problems.append(f"the desktop is {desktop}, not KDE Plasma")
    if ctx.which("qdbus6") and (wayland_display or session_type):
        result = ctx.run(
            ["qdbus6", "org.kde.KWin", "/KWin", "org.freedesktop.DBus.Introspectable.Introspect"],
            timeout=2.0,
        )
        if result.returncode != 0:
            problems.append("KWin is not answering on D-Bus")
    if errors:
        return Outcome(
            "error",
            "Caelestia needs a KDE Wayland session",
            errors[0],
            evidence + [f"problem: {item}" for item in errors + problems],
            manual_fix("Log in to a Plasma Wayland session"),
        )
    if problems:
        return Outcome(
            "warning",
            "The session is not a typical KDE Plasma Wayland session",
            problems[0],
            evidence + [f"problem: {item}" for item in problems],
            manual_fix("Log in to a Plasma Wayland session"),
        )
    title = "The session is KDE Plasma on Wayland" if "kde" in desktop.lower() else "The session is Wayland"
    return Outcome("ok", title, evidence=evidence)
