"""Config JSON and live config-diagnostic checks."""

from __future__ import annotations

import json
import os
import shlex
from pathlib import Path

from ..context import Context
from ..model import Outcome, doctor_check, explicit_fix, manual_fix, plural


@doctor_check("config.parse", fix_kinds=("manual",))
def check_config_parse(ctx: Context) -> Outcome:
    files = [ctx.shell_json, ctx.tokens_json]
    problems: list[str] = []
    evidence: list[str] = []
    present = 0
    first_bad: Path | None = None
    for path in files:
        if not path.exists():
            evidence.append(f"{path.name}: not present")
            continue
        present += 1
        text = ctx.read(path)
        try:
            data = json.loads(text)
        except ValueError as exc:
            line = getattr(exc, "lineno", "?")
            col = getattr(exc, "colno", "?")
            problems.append(f"{path}: line {line}, column {col}: {exc}")
            evidence.append(f"{path}: invalid JSON")
            if first_bad is None:
                first_bad = path
            continue
        if not isinstance(data, dict):
            problems.append(f"{path}: the top-level value must be an object")
            evidence.append(f"{path}: {type(data).__name__}")
            if first_bad is None:
                first_bad = path
        else:
            evidence.append(f"{path}: valid JSON")
    if problems:
        return Outcome(
            "error",
            "The shell config is not valid JSON",
            problems[0],
            evidence + problems[1:],
            manual_fix(
                "Find the JSON error",
                f"python3 -m json.tool {shlex.quote(str(first_bad or ctx.shell_json))}",
                ui="open_config",
                ui_target=str(first_bad or ctx.shell_json),
            ),
        )
    if present == 0:
        return Outcome("info", "No custom config yet", "Defaults are in use until a config is saved.", evidence)
    return Outcome("ok", "The shell config is valid JSON", evidence=evidence)


@doctor_check("config.writable", fix_kinds=("manual",))
def check_config_writable(ctx: Context) -> Outcome:
    directory = ctx.caelestia_config_dir
    evidence: list[str] = []
    if directory.exists():
        if not directory.is_dir():
            return Outcome(
                "error",
                "The config path is not a directory",
                str(directory),
                [f"path: {directory}"],
                manual_fix("Inspect the config path", f"ls -ld {shlex.quote(str(directory))}",
                           ui="open_folder", ui_target=str(directory)),
            )
        if not os.access(directory, os.W_OK | os.X_OK):
            return Outcome(
                "warning",
                "The config directory is not writable",
                "The shell cannot save settings until the directory is writable.",
                [f"path: {directory}", f"owner: {directory.stat().st_uid}"],
                manual_fix("Fix config ownership", f'sudo chown -R "$USER" {shlex.quote(str(directory))}',
                           ui="open_folder", ui_target=str(directory)),
            )
        evidence.append(f"directory: {directory}")
    else:
        parent = ctx.config_home
        if not parent.exists() or not os.access(parent, os.W_OK | os.X_OK):
            return Outcome(
                "warning",
                "The config directory cannot be created",
                f"{parent} is not writable.",
                [f"path: {parent}"],
                manual_fix("Fix config ownership", f'sudo chown -R "$USER" {shlex.quote(str(parent))}',
                           ui="open_folder", ui_target=str(parent)),
            )
        evidence.append(f"directory: {directory} (will be created)")
    for path in (ctx.shell_json, ctx.tokens_json):
        if path.exists() and not os.access(path, os.W_OK):
            return Outcome(
                "warning",
                f"{path.name} is not writable",
                "The shell cannot save changes to this config file.",
                evidence + [f"file: {path}"],
                manual_fix("Fix config ownership", f'sudo chown "$USER" {shlex.quote(str(path))}',
                           ui="open_folder", ui_target=str(path.parent)),
            )
    return Outcome("ok", "The config directory is writable", evidence=evidence)


@doctor_check("config.live-diagnostics", requires=("config.parse",), fix_kinds=("explicit", "manual"))
def check_config_live_diagnostics(ctx: Context) -> Outcome:
    live = ctx.live_facts()
    if live is None:
        return Outcome("skipped", "Live shell state is unavailable", "Start the shell or run from within it.")
    diagnostics = live.get("configDiagnostics")
    if not isinstance(diagnostics, list):
        return Outcome("skipped", "Live config diagnostics are unavailable")
    if not diagnostics:
        return Outcome("ok", "The shell read every config option")
    entries: list[str] = []
    options: list[str] = []
    for item in diagnostics:
        if not isinstance(item, dict):
            continue
        option = str(item.get("option") or "")
        message = str(item.get("message") or "")
        entries.append(f"{option}: {message}" if option else message)
        if option and option not in options:
            options.append(option)
    if not entries:
        return Outcome("info", "The shell reported a config diagnostic", str(diagnostics)[:300])
    config_path = str(ctx.shell_json)
    if options:
        fix = explicit_fix(
            "Remove invalid option" if len(options) == 1 else "Remove invalid options",
            "remove_config_options",
            "caelestia doctor --fix config.live-diagnostics",
            target="\n".join(options),
            ui="open_config",
            ui_target=config_path,
        )
    else:
        fix = manual_fix(
            "Open the config file",
            f"xdg-open {shlex.quote(config_path)}",
            ui="open_config",
            ui_target=config_path,
        )
    return Outcome(
        "warning",
        plural(len(entries), "config option") + " could not be read",
        entries[0],
        entries[:20],
        fix,
    )
