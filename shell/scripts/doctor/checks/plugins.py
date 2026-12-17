"""Plugin manifest and load-state checks."""

from __future__ import annotations

import json
import shlex
from pathlib import Path

from ..context import Context
from ..model import Outcome, doctor_check, explicit_fix, manual_fix, plural


@doctor_check("plugins.manifests", fix_kinds=("manual",))
def check_plugins_manifests(ctx: Context) -> Outcome:
    bases = [ctx.plugins_bundled_dir, ctx.plugins_user_dir]
    existing = [base for base in bases if base.is_dir()]
    if not existing:
        return Outcome("ok", "No plugin folders are installed")
    problems: list[str] = []
    first_bad: Path | None = None
    seen = 0
    for base in existing:
        try:
            folders = sorted(entry for entry in base.iterdir() if entry.is_dir())
        except OSError as exc:
            problems.append(f"{base}: {exc}")
            continue
        for folder in folders:
            seen += 1
            manifest = folder / "metadata.json"
            if not manifest.is_file():
                problems.append(f"{folder.name}: metadata.json is missing")
                first_bad = first_bad or folder
                continue
            try:
                data = json.loads(manifest.read_text(encoding="utf-8", errors="replace"))
            except OSError as exc:
                problems.append(f"{folder.name}: metadata.json could not be read ({exc})")
                first_bad = first_bad or folder
                continue
            except ValueError:
                problems.append(f"{folder.name}: metadata.json is not valid JSON")
                first_bad = first_bad or folder
                continue
            if not isinstance(data, dict) or not str(data.get("id", "")).strip() or not str(data.get("name", "")).strip():
                problems.append(f"{folder.name}: metadata.json is missing an id or a name")
                first_bad = first_bad or folder
    if not seen:
        return Outcome("ok", "No plugins are installed", evidence=[str(base) for base in existing])
    if problems:
        folder_hint = str(first_bad or existing[0])
        return Outcome(
            "warning",
            plural(len(problems), "plugin manifest") + " need attention",
            problems[0],
            problems[:20],
            manual_fix(
                "Inspect the plugin folder",
                f"ls -l {shlex.quote(folder_hint)}",
                ui="open_folder",
                ui_target=folder_hint,
            ),
        )
    return Outcome("ok", "Every plugin manifest is valid", f"Checked {plural(seen, 'plugin')}.")


@doctor_check("plugins.load-errors", requires=("install.qml-libraries",), fix_kinds=("explicit",))
def check_plugins_load_errors(ctx: Context) -> Outcome:
    live = ctx.live_facts()
    errors: dict[str, str] = {}
    source = ""
    if isinstance(live, dict) and isinstance(live.get("pluginLoadErrors"), dict):
        source = "live shell state"
        for key, value in live["pluginLoadErrors"].items():
            errors[str(key)] = str(value)
        if not errors:
            return Outcome("ok", "Every enabled plugin loaded")
    else:
        tail = ctx.journal_tail(200)
        if not tail.strip():
            return Outcome("skipped", "Live plugin state is unavailable", "Start the shell or run from within it.")
        source = "the recent shell journal"
        for line in tail.splitlines():
            stripped = line.strip()
            if "Plugin compile error:" in stripped:
                errors.setdefault(stripped[:160], "compile error")
            elif "Plugin manifest is not JSON" in stripped or "Plugin manifest rejected" in stripped:
                errors.setdefault(stripped[:160], "invalid manifest")
        if not errors:
            return Outcome("info", "No plugin load errors in the recent shell log", evidence=[source])
    entries = [f"{key}: {value}" if value else key for key, value in errors.items()]
    if source == "live shell state":
        disable_id = next((key for key in errors if "/" not in key), "")
        if disable_id:
            name = disable_id.split(":", 1)[0]
            fix = explicit_fix(
                f"Turn off {name}",
                "disable_plugin",
                "caelestia doctor --fix plugins.load-errors",
                target=disable_id,
                route="shell",
            )
        else:
            folder = next(iter(errors))
            fix = manual_fix(
                "Inspect the plugin folder",
                f"ls -l {shlex.quote(folder)}",
                ui="open_folder",
                ui_target=folder if "/" in folder else str(ctx.plugins_user_dir),
            )
    else:
        fix = manual_fix(
            "Inspect the shell log",
            f"journalctl --user -u {ctx.unit} -n 200 --no-pager",
            ui="open_log",
            ui_target=ctx.unit,
        )
    return Outcome(
        "error",
        plural(len(entries), "plugin") + " failed to load",
        f"{entries[0]} ({source})",
        entries[:20],
        fix,
    )


@doctor_check("plugins.suspect", fix_kinds=("explicit",))
def check_plugins_suspect(ctx: Context) -> Outcome:
    live = ctx.live_facts()
    if live is None or "suspect" not in live:
        return Outcome("skipped", "Live shell state is unavailable", "Start the shell or run from within it.")
    suspect = live.get("suspect")
    if not isinstance(suspect, dict) or not suspect:
        return Outcome("ok", "No plugin is suspected of causing a failure")
    plugin_id = str(suspect.get("id") or suspect.get("name") or "")
    name = str(suspect.get("name") or plugin_id)
    if not plugin_id:
        return Outcome("ok", "No plugin is suspected of causing a failure")
    return Outcome(
        "warning",
        f"Plugin {name} may have caused the last failure",
        "It was the last plugin switched on before the shell entered safe mode.",
        [f"plugin: {plugin_id}"],
        explicit_fix(
            f"Turn off {name}",
            "disable_plugin",
            "caelestia doctor --fix plugins.suspect",
            target=plugin_id,
            route="shell",
        ),
    )
