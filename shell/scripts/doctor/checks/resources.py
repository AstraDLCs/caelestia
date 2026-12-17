"""State directory, disk, inotify and journal checks."""

from __future__ import annotations

import os
import re
import shlex
import shutil
import stat

from ..context import Context
from ..model import (
    DISK_ERROR_BYTES,
    DISK_WARNING_BYTES,
    INOTIFY_WARNING,
    Outcome,
    auto_fix,
    doctor_check,
    manual_fix,
    plural,
)


@doctor_check("resources.state-dir", fix_kinds=("auto", "manual"))
def check_resources_state_dir(ctx: Context) -> Outcome:
    directory = ctx.health_dir
    if not directory.exists():
        return Outcome(
            "warning",
            "The state directory does not exist",
            "The shell records its health and update state here.",
            [f"path: {directory}"],
            auto_fix(
                "Create the state directory",
                "create_state_dir",
                f"mkdir -p -m 700 {shlex.quote(str(directory))}",
            ),
        )
    if not directory.is_dir():
        return Outcome(
            "error",
            "The state path is not a directory",
            str(directory),
            [f"path: {directory}"],
            manual_fix("Inspect the state path", f"ls -ld {shlex.quote(str(directory))}"),
        )
    try:
        info = directory.stat()
    except OSError as exc:
        return Outcome("error", "The state directory cannot be read", str(exc), [f"path: {directory}"])
    evidence = [f"path: {directory}", f"owner: {info.st_uid}", f"mode: {stat.filemode(info.st_mode)}"]
    if not os.access(directory, os.W_OK | os.X_OK):
        if info.st_uid == os.getuid():
            return Outcome(
                "error",
                "The state directory is not writable",
                "The shell cannot record health or update state until it is writable.",
                evidence,
                auto_fix(
                    "Restore write permission",
                    "fix_state_dir_perms",
                    f"chmod u+rwx {shlex.quote(str(directory))}",
                ),
            )
        return Outcome(
            "error",
            "The state directory is owned by another user",
            f"{directory} is owned by uid {info.st_uid}, not {os.getuid()}.",
            evidence,
            manual_fix("Fix state directory ownership", f'sudo chown -R "$USER" {shlex.quote(str(directory))}'),
        )
    return Outcome("ok", "The state directory is writable", evidence=evidence)


@doctor_check("resources.disk", fix_kinds=("manual",))
def check_resources_disk(ctx: Context) -> Outcome:
    paths = [ctx.home]
    if not ctx.health_dir.exists():
        ancestor = ctx.health_dir
        while not ancestor.exists() and ancestor != ancestor.parent:
            ancestor = ancestor.parent
        if ancestor not in paths:
            paths.append(ancestor)
    else:
        paths.append(ctx.health_dir)
    evidence: list[str] = []
    worst_free = None
    for path in paths:
        try:
            usage = shutil.disk_usage(path)
        except OSError:
            continue
        gib = usage.free / (1024 ** 3)
        evidence.append(f"{path}: {gib:.1f} GiB free of {usage.total / (1024 ** 3):.1f} GiB")
        if worst_free is None or usage.free < worst_free:
            worst_free = usage.free
    if worst_free is None:
        return Outcome("skipped", "Disk space could not be read")
    if worst_free < DISK_ERROR_BYTES:
        return Outcome(
            "error",
            "Disk space is critically low",
            f"Less than {DISK_ERROR_BYTES // (1024 ** 2)} MiB is free.",
            evidence,
            manual_fix(
                "Open Storage",
                "du -xh --max-depth=1 ~ 2>/dev/null | sort -h | tail -n 10",
                ui="open_page",
                ui_target="storage",
            ),
        )
    if worst_free < DISK_WARNING_BYTES:
        return Outcome(
            "warning",
            "Disk space is low",
            f"Less than {DISK_WARNING_BYTES // (1024 ** 3)} GiB is free.",
            evidence,
            manual_fix(
                "Open Storage",
                "du -xh --max-depth=1 ~ 2>/dev/null | sort -h | tail -n 10",
                ui="open_page",
                ui_target="storage",
            ),
        )
    return Outcome("ok", "Enough free disk space", evidence=evidence)


@doctor_check("resources.inotify", fix_kinds=("manual",))
def check_resources_inotify(ctx: Context) -> Outcome:
    path = ctx.proc_root / "sys/fs/inotify/max_user_watches"
    try:
        value = int(path.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        return Outcome("skipped", "inotify limits are not readable")
    if value < INOTIFY_WARNING:
        return Outcome(
            "warning",
            "The inotify watch limit is low",
            f"fs.inotify.max_user_watches is {value}; the shell and its file watchers may fail.",
            [f"fs.inotify.max_user_watches: {value}"],
            manual_fix(
                "Raise the inotify limit",
                "echo 'fs.inotify.max_user_watches=524288' | sudo tee /etc/sysctl.d/99-caelestia.conf "
                "&& sudo sysctl --system",
            ),
        )
    return Outcome("ok", "The inotify watch limit is sufficient", f"fs.inotify.max_user_watches is {value}.")


JOURNAL_ERROR_RE = re.compile(
    r"(?i)(\bERROR:|\bFailed to load configuration\b|QQmlApplicationEngine failed|"
    r"Cannot load library|Type [^\s]+ unavailable)"
)


@doctor_check("resources.journal-errors", fix_kinds=("manual",))
def check_resources_journal_errors(ctx: Context) -> Outcome:
    if ctx.which("journalctl") is None:
        return Outcome("skipped", "journalctl is not available")
    tail = ctx.journal_tail(200)
    if not tail.strip():
        return Outcome("ok", "The shell journal is empty")
    matches: list[str] = []
    for line in tail.splitlines():
        if JOURNAL_ERROR_RE.search(line):
            cleaned = line.strip()
            if cleaned and cleaned not in matches:
                matches.append(cleaned[:200])
    if not matches:
        return Outcome("ok", "No errors in the recent shell log")
    return Outcome(
        "warning",
        plural(len(matches), "error line") + " in the recent shell log",
        matches[-1],
        matches[-5:],
        manual_fix(
            "Open the shell log",
            f"journalctl --user -u {ctx.unit} -n 200 --no-pager",
            ui="open_log",
            ui_target=ctx.unit,
        ),
    )
