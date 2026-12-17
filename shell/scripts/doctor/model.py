"""Shared types, values and the check registry."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from datetime import datetime
from typing import TYPE_CHECKING, Any, Callable

if TYPE_CHECKING:
    from .context import Context

SCHEMA = 1
CHECK_TIMEOUT = 8.0
CMD_TIMEOUT = 2.0
JOURNAL_TIMEOUT = 5.0
SAFE_MODE_AFTER = 3
CRASH_LOOP_COUNT = 2
CRASH_LOOP_WINDOW_SECONDS = 900
DISK_WARNING_BYTES = 1024 ** 3
DISK_ERROR_BYTES = 200 * 1024 * 1024
INOTIFY_WARNING = 65536

ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
CATEGORY_ORDER = (
    "Startup",
    "Install",
    "Environment",
    "Config",
    "Plugins",
    "KDE",
    "Dependencies",
    "Services",
    "Resources",
)
CATEGORY_BY_PREFIX = {
    "startup": "Startup",
    "install": "Install",
    "env": "Environment",
    "config": "Config",
    "plugins": "Plugins",
    "kde": "KDE",
    "deps": "Dependencies",
    "services": "Services",
    "resources": "Resources",
}

CRASH_SIGNALS = {
    4: "illegal instruction (SIGILL)",
    6: "aborted (SIGABRT)",
    7: "bus error (SIGBUS)",
    8: "floating point error (SIGFPE)",
    11: "segmentation fault (SIGSEGV)",
}


def clean(text: str) -> str:
    return ANSI_RE.sub("", text or "")


def plural(count: int, word: str) -> str:
    return f"{count} {word}" if count == 1 else f"{count} {word}s"


def format_when(epoch: Any) -> str:
    try:
        return datetime.fromtimestamp(float(epoch)).strftime("%d %b %Y, %H:%M")
    except (TypeError, ValueError, OSError, OverflowError):
        return str(epoch)


def crash_text(result: str, status: str) -> str:
    if result == "timeout":
        return "timed out"
    if result == "signal":
        try:
            code = int(str(status))
        except ValueError:
            return f"killed by signal {status}"
        return CRASH_SIGNALS.get(code, f"killed by signal {status}")
    return f"exited with status {status}"


def recovery_text(kind: str, detail: str) -> tuple[str, str]:
    if kind == "rolled-back":
        title = "Caelestia rolled back the update"
        body = (
            f"The new build did not start, so the previous one ({detail}) was put back. "
            "Nothing you had was deleted."
            if detail
            else "The new build did not start, so the previous one was put back. Nothing you had was deleted."
        )
        return title, body
    if kind == "native-crash":
        return (
            f"Caelestia restarted without plugins after crashing {CRASH_LOOP_COUNT} times",
            f"The shell crashed {CRASH_LOOP_COUNT} times in a row, so it was started with plugins "
            "turned off. Nothing was deleted and your settings are unchanged.",
        )
    if kind == "safe-mode":
        return (
            "Caelestia needed safe mode",
            f"The shell failed to start {SAFE_MODE_AFTER} times in a row, so it was started with "
            "plugins turned off. Nothing was deleted and your settings are unchanged.",
        )
    return kind or "Caelestia recovered", detail or "The shell had to recover from a problem."


@dataclass
class Fix:
    kind: str = "manual"
    label: str = ""
    route: str = "manual"
    action: str = ""
    target: str = ""
    command: str = ""
    ui: str = ""
    ui_target: str = ""

    def as_dict(self) -> dict:
        data = {
            "kind": self.kind,
            "route": self.route,
            "label": self.label,
            "command": self.command,
        }
        if self.action:
            data["action"] = self.action
        if self.target:
            data["target"] = self.target
        if self.ui:
            data["ui"] = self.ui
        if self.ui_target:
            data["uiTarget"] = self.ui_target
        return data


@dataclass
class Outcome:
    status: str
    title: str
    detail: str = ""
    evidence: list[str] = field(default_factory=list)
    fix: Fix | None = None
    blocked_by: list[str] = field(default_factory=list)
    fixed: bool = False
    docs: str = ""


@dataclass
class RunResult:
    returncode: int
    stdout: str
    stderr: str
    missing: bool = False


@dataclass
class CheckSpec:
    id: str
    category: str
    func: Callable[["Context"], Outcome]
    requires: tuple[str, ...] = ()
    timeout: float = CHECK_TIMEOUT
    fix_kinds: tuple[str, ...] = ()


CHECKS: list[CheckSpec] = []
CHECK_BY_ID: dict[str, CheckSpec] = {}


def doctor_check(check_id: str, *, requires: tuple[str, ...] = (), timeout: float = CHECK_TIMEOUT,
                 fix_kinds: tuple[str, ...] = ()) -> Callable:
    def decorate(func: Callable[["Context"], Outcome]) -> Callable[["Context"], Outcome]:
        prefix = check_id.split(".", 1)[0]
        spec = CheckSpec(check_id, CATEGORY_BY_PREFIX[prefix], func, tuple(requires), timeout, tuple(fix_kinds))
        CHECKS.append(spec)
        CHECK_BY_ID[check_id] = spec
        return func

    return decorate


def auto_fix(label: str, action: str, command: str = "", target: str = "",
             ui: str = "", ui_target: str = "") -> Fix:
    return Fix(kind="auto", label=label, route="doctor", action=action, target=target,
               command=command or "caelestia doctor --fix", ui=ui, ui_target=ui_target)


def explicit_fix(label: str, action: str, command: str = "", target: str = "", route: str = "doctor",
                 ui: str = "", ui_target: str = "") -> Fix:
    return Fix(kind="explicit", label=label, route=route, action=action, target=target, command=command,
               ui=ui, ui_target=ui_target)


def manual_fix(label: str, command: str = "", ui: str = "", ui_target: str = "") -> Fix:
    return Fix(kind="manual", label=label, route="manual", command=command, ui=ui, ui_target=ui_target)
