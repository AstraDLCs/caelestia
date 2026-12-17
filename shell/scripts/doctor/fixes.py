"""Shell-owned fix actions, behind an explicit allowlist."""

from __future__ import annotations

import json
import os
import re
import shutil
import stat
import tempfile
import time
from pathlib import Path
from typing import Any, Callable

from .context import Context
from .model import RunResult

SERVICE_RE = re.compile(r"^[A-Za-z0-9_.@-]+\.service$")
UNIT_RE = re.compile(r"^[A-Za-z0-9_.@-]+\.(service|timer)$")
ALLOWED_RESTART_SERVICES = {"cliphist.service"}
ALLOWED_ENABLE_SERVICES = {"cliphist.service"}
ALLOWED_UNITS = {"caelestia-shell.service", "caelestia-update-checker.timer"}
ALLOWED_LEGACY_SERVICES = {"qs-kwin-bridge.service", "kde-material-you-colors.service"}


def _systemctl(ctx: Context, *args: str, success: str) -> tuple[bool, str]:
    if not ctx.which("systemctl"):
        return False, "systemctl is not available"
    result = ctx.systemctl(*args)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, success


def _run_helper(ctx: Context, *args: str) -> RunResult:
    return ctx.run(["bash", str(ctx.helper), *args], timeout=10.0)


def _helper_action(ctx: Context, *args: str, success: str) -> tuple[bool, str]:
    result = _run_helper(ctx, *args)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"shell-health.sh exited with status {result.returncode}"
    return True, success


def _doctor_reset_failed_units(ctx: Context, target: str) -> tuple[bool, str]:
    units = [unit for unit in target.split(",") if unit] or [ctx.unit]
    if any(not SERVICE_RE.match(unit) for unit in units):
        return False, f"Refusing to reset an unexpected unit name: {target}"
    return _systemctl(
        ctx, "reset-failed", *units, success=f"Reset the failed state of {', '.join(units)}"
    )


def _doctor_create_state_dir(ctx: Context, target: str) -> tuple[bool, str]:
    try:
        ctx.health_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(ctx.health_dir, 0o700)
    except OSError as exc:
        return False, str(exc)
    return True, f"Created {ctx.health_dir}"


def _doctor_fix_state_dir_perms(ctx: Context, target: str) -> tuple[bool, str]:
    try:
        info = ctx.health_dir.stat()
        if info.st_uid != os.getuid():
            return False, "The state directory is owned by another user"
        os.chmod(ctx.health_dir, stat.S_IMODE(info.st_mode) | stat.S_IRWXU)
    except OSError as exc:
        return False, str(exc)
    return True, f"Restored permissions on {ctx.health_dir}"


def _doctor_create_runtime_fallback(ctx: Context, target: str) -> tuple[bool, str]:
    path = ctx.fallback_runtime_dir()
    try:
        path.mkdir(parents=True, exist_ok=True)
        os.chmod(path, 0o700)
    except OSError as exc:
        return False, str(exc)
    return True, f"Created {path}"


def _doctor_chmod_runtime_dir(ctx: Context, target: str) -> tuple[bool, str]:
    path = Path(target) if target else ctx.runtime_dir()
    if path is None:
        return False, "XDG_RUNTIME_DIR is not set"
    try:
        info = path.stat()
        if info.st_uid != os.getuid():
            return False, "The runtime directory is owned by another user"
        os.chmod(path, 0o700)
    except OSError as exc:
        return False, str(exc)
    return True, f"Restricted {path} to 700"


def _doctor_unset_legacy_safe_mode(ctx: Context, target: str) -> tuple[bool, str]:
    return _systemctl(
        ctx,
        "unset-environment",
        "CAELESTIA_SAFE_MODE",
        success="Removed the stale CAELESTIA_SAFE_MODE from the user manager",
    )


def _doctor_ack_recovery(ctx: Context, target: str) -> tuple[bool, str]:
    return _helper_action(ctx, "ack", success="Marked the recovery notice as seen")


def _doctor_clear_record(ctx: Context, target: str) -> tuple[bool, str]:
    return _helper_action(ctx, "clear", success="Cleared the start and crash record")


def _restart_unit(ctx: Context) -> tuple[bool, str]:
    return _systemctl(ctx, "restart", ctx.unit, success=f"Restarted {ctx.unit}")


def _doctor_safe_mode_off(ctx: Context, target: str) -> tuple[bool, str]:
    changed, message = _helper_action(ctx, "safe-mode", "off", success="Safe mode is off")
    if not changed:
        return False, message
    if not ctx.which("systemctl"):
        return False, "Safe mode was cleared, but systemctl is not available to restart the shell"
    ctx.systemctl("unset-environment", "CAELESTIA_SAFE_MODE")
    ctx.systemctl("reset-failed", ctx.unit)
    return _restart_unit(ctx)


def _doctor_safe_mode_on(ctx: Context, target: str) -> tuple[bool, str]:
    changed, message = _helper_action(ctx, "safe-mode", "on", success="Safe mode is on")
    if not changed:
        return False, message
    if not ctx.which("systemctl"):
        return True, "Safe mode is on; restart the shell to apply it"
    ctx.systemctl("reset-failed", ctx.unit)
    return _restart_unit(ctx)


def _doctor_start_shell(ctx: Context, target: str) -> tuple[bool, str]:
    return _systemctl(ctx, "start", ctx.unit, success=f"Started {ctx.unit}")


def _doctor_restart_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_RESTART_SERVICES:
        return False, f"Refusing to restart an unexpected service: {target}"
    return _systemctl(ctx, "restart", target, success=f"Restarted {target}")


def _config_path_tokens(option: str) -> list[str | int]:
    tokens: list[str | int] = []
    for match in re.finditer(r"([^.[\]]+)|\[([0-9]+)\]", option):
        if match.group(1) is not None:
            tokens.append(match.group(1))
        else:
            tokens.append(int(match.group(2)))
    return tokens


def _remove_json_path(data: Any, tokens: list[str | int]) -> bool:
    if not tokens:
        return False
    current = data
    for token in tokens[:-1]:
        if isinstance(token, int):
            if not isinstance(current, list) or token >= len(current):
                return False
            current = current[token]
        else:
            if not isinstance(current, dict) or token not in current:
                return False
            current = current[token]
    last = tokens[-1]
    if isinstance(last, int):
        if not isinstance(current, list) or last >= len(current):
            return False
        del current[last]
        return True
    if not isinstance(current, dict) or last not in current:
        return False
    del current[last]
    return True


def _backup_path(path: Path) -> Path:
    stamp = time.strftime("%Y%m%d-%H%M%S")
    candidate = path.with_name(f"{path.name}.bak-{stamp}")
    index = 1
    while candidate.exists():
        candidate = path.with_name(f"{path.name}.bak-{stamp}-{index}")
        index += 1
    return candidate


def _doctor_remove_config_options(ctx: Context, target: str) -> tuple[bool, str]:
    options = [line.strip() for line in target.splitlines() if line.strip()]
    if not options:
        return False, "No config option was named for removal"
    path = ctx.shell_json
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        return False, f"Could not read {path}: {exc}"
    try:
        data = json.loads(text)
    except ValueError as exc:
        return False, f"{path} is not valid JSON: {exc}"
    if not isinstance(data, dict):
        return False, f"{path} does not contain a JSON object"
    removed: list[str] = []
    missing: list[str] = []
    for option in options:
        if _remove_json_path(data, _config_path_tokens(option)):
            removed.append(option)
        else:
            missing.append(option)
    if not removed:
        return False, f"None of the reported options were found in {path}"
    try:
        info = path.stat()
        backup = _backup_path(path)
        shutil.copy2(path, backup)
        content = json.dumps(data, indent=4, ensure_ascii=False) + "\n"
        with tempfile.NamedTemporaryFile(
            "w",
            dir=path.parent,
            prefix=f".{path.name}.",
            suffix=".tmp",
            encoding="utf-8",
            newline="\n",
            delete=False,
        ) as handle:
            temporary = Path(handle.name)
            handle.write(content)
        try:
            os.chmod(temporary, stat.S_IMODE(info.st_mode))
            os.replace(temporary, path)
        except OSError:
            temporary.unlink(missing_ok=True)
            raise
    except OSError as exc:
        return False, f"Could not update {path}: {exc}"
    message = f"Removed {', '.join(removed)} from {path.name} (backup: {backup.name})"
    if missing:
        message += f"; not found: {', '.join(missing)}"
    return True, message


def _doctor_enable_start_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_ENABLE_SERVICES:
        return False, f"Refusing to enable an unexpected service: {target}"
    ctx.systemctl("reset-failed", target)
    return _systemctl(ctx, "enable", "--now", target, success=f"Enabled and started {target}")


def _doctor_enable_unit(ctx: Context, target: str) -> tuple[bool, str]:
    unit = target or ctx.unit
    if unit != ctx.unit and unit not in ALLOWED_UNITS:
        return False, f"Refusing to enable an unexpected unit: {unit}"
    if not UNIT_RE.match(unit):
        return False, f"Refusing to enable an unexpected unit: {unit}"
    if not ctx.which("systemctl"):
        return False, "systemctl is not available"
    ctx.systemctl("unmask", unit)
    return _systemctl(ctx, "enable", "--now", unit, success=f"Enabled {unit}")


def _doctor_disable_legacy_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_LEGACY_SERVICES:
        return False, f"Refusing to disable an unexpected service: {target}"
    return _systemctl(ctx, "disable", "--now", target, success=f"Disabled {target}")


def _shell_disable_plugin(ctx: Context, target: str) -> tuple[bool, str]:
    if not target:
        return False, "The plugin id is empty"
    helper = ctx.env.get("CAELESTIA_SHELL_IPC") or ctx.which("caelestia-shell-ipc")
    if helper:
        result = ctx.run([helper, "call", "shellHealth", "disablePlugin", target], timeout=3.0)
    else:
        quickshell = ctx.which("quickshell") or ctx.which("qs")
        if not quickshell:
            return False, "The shell IPC helper is not available"
        result = ctx.run(
            [
                quickshell,
                "-p",
                str(ctx.shell_config),
                "ipc",
                "--any-display",
                "call",
                "shellHealth",
                "disablePlugin",
                target,
            ],
            timeout=3.0,
        )
    if result.returncode != 0:
        return False, result.stderr.strip() or result.stdout.strip() or f"IPC exited with status {result.returncode}"
    return True, f"Turned off plugin {target}"


DOCTOR_ACTIONS: dict[str, Callable[[Context, str], tuple[bool, str]]] = {
    "reset_failed_units": _doctor_reset_failed_units,
    "create_state_dir": _doctor_create_state_dir,
    "fix_state_dir_perms": _doctor_fix_state_dir_perms,
    "create_runtime_fallback": _doctor_create_runtime_fallback,
    "chmod_runtime_dir": _doctor_chmod_runtime_dir,
    "unset_legacy_safe_mode": _doctor_unset_legacy_safe_mode,
    "ack_recovery": _doctor_ack_recovery,
    "clear_record": _doctor_clear_record,
    "safe_mode_off": _doctor_safe_mode_off,
    "safe_mode_on": _doctor_safe_mode_on,
    "restart_shell": lambda ctx, target: _restart_unit(ctx),
    "start_shell": _doctor_start_shell,
    "restart_service": _doctor_restart_service,
    "enable_start_service": _doctor_enable_start_service,
    "enable_unit": _doctor_enable_unit,
    "remove_config_options": _doctor_remove_config_options,
    "disable_legacy_service": _doctor_disable_legacy_service,
}

SHELL_ACTIONS: dict[str, Callable[[Context, str], tuple[bool, str]]] = {
    "disable_plugin": _shell_disable_plugin,
}
