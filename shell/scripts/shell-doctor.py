#!/usr/bin/env python3
"""Diagnose the Caelestia shell and fix the problems the shell owns.

The startup ladder in shell-health.sh records what happened; this is what looks at
the machine now. It checks the install, environment, config, plugins, KDE
integration, dependencies, services and resources, then reports each finding with
a stable id, evidence and the action that resolves it.

Nothing is sent anywhere and nothing changes during a scan. Fixes are an explicit
allowlist of shell-owned actions: restart the shell, write or clear its flags,
toggle a plugin, reload a service. Everything else is printed as a command for the
person to run.

Exit codes: 0 no errors (warnings allowed unless --strict), 1 errors remain (or a
requested fix did not resolve), 2 usage or engine failure.

The output contract is schema 1: one JSON document on stdout with --json, and all
diagnostics on stderr. Human output is grouped by category.

    shell-doctor.py [CHECKS...] [--category CAT] [--json] [--verbose] [--list]
                    [--fix ID...] [--auto-fix] [--dry-run] [--strict]
                    [--live PATH]
"""

from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any, Callable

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
SERVICE_RE = re.compile(r"^[A-Za-z0-9_.@-]+\.service$")
ALLOWED_RESTART_SERVICES = {"cliphist.service"}
ALLOWED_ENABLE_SERVICES = {"cliphist.service"}
ALLOWED_LEGACY_SERVICES = {"qs-kwin-bridge.service", "kde-material-you-colors.service"}

RESET = "\033[0m"
COLOURS = {
    "ok": "\033[32m",
    "info": "\033[36m",
    "warning": "\033[33m",
    "error": "\033[31m",
    "skipped": "\033[2m",
}
SYMBOLS = {"ok": "✓", "info": "·", "warning": "!", "error": "✗", "skipped": "–"}
SEVERITY_ORDER = {"error": 4, "warning": 3, "info": 2, "ok": 1, "skipped": 0}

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

    def as_dict(self) -> dict:
        data = {
            "kind": self.kind,
            "route": self.route,
            "label": self.label,
            "command": self.command,
        }
        if self.action:
            data["action"] = self.action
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


def auto_fix(label: str, action: str, command: str = "", target: str = "") -> Fix:
    return Fix(kind="auto", label=label, route="doctor", action=action, target=target,
               command=command or "caelestia doctor --fix")


def explicit_fix(label: str, action: str, command: str = "", target: str = "", route: str = "doctor") -> Fix:
    return Fix(kind="explicit", label=label, route=route, action=action, target=target, command=command)


def manual_fix(label: str, command: str = "") -> Fix:
    return Fix(kind="manual", label=label, route="manual", command=command)


class Context:
    """Everything a check reads, resolved once the same way the shell scripts resolve it."""

    def __init__(self, args: argparse.Namespace):
        self.args = args
        self.env = dict(os.environ)
        home = self.env.get("HOME") or os.path.expanduser("~")
        self.home = Path(home)
        state_home = Path(self.env.get("XDG_STATE_HOME") or self.home / ".local/state")
        self.health_dir = Path(self.env.get("CAELESTIA_HEALTH_DIR") or state_home / "caelestia")
        self.config_home = Path(self.env.get("XDG_CONFIG_HOME") or self.home / ".config")
        self.cache_home = Path(self.env.get("XDG_CACHE_HOME") or self.home / ".cache")
        self.data_home = Path(self.env.get("XDG_DATA_HOME") or self.home / ".local/share")
        self.crashes_dir = Path(
            self.env.get("CAELESTIA_CRASHES_DIR") or self.cache_home / "quickshell/crashes"
        )
        self.unit = self.env.get("CAELESTIA_HEALTH_UNIT") or "caelestia-shell.service"
        self.shell_config = self._resolve_shell_config()
        self.config_dir = self.shell_config.parent
        self.scripts_dir = self.config_dir / "scripts"
        self.helper = self._resolve_helper()
        self.install_dir = self._resolve_install_dir()
        self.caelestia_config_dir = self.config_home / "caelestia"
        self.shell_json = self.caelestia_config_dir / "shell.json"
        self.tokens_json = self.caelestia_config_dir / "shell-tokens.json"
        self.plugins_user_dir = Path(
            self.env.get("CAELESTIA_PLUGINS_DIR") or self.caelestia_config_dir / "plugins"
        )
        self.plugins_bundled_dir = self.config_dir / "modules/plugins"
        self.proc_root = Path(self.env.get("CAELESTIA_DOCTOR_PROC_ROOT") or "/proc")
        self.live_path = Path(args.live) if getattr(args, "live", None) else self.health_dir / "doctor-live.json"
        self.verbose = bool(getattr(args, "verbose", False))
        self._live_loaded = False
        self._live: dict | None = None
        self._shell_pid_loaded = False
        self._shell_pid: int | None = None
        self._os_release_loaded = False
        self._os_release: dict[str, str] = {}

    def _resolve_shell_config(self) -> Path:
        explicit = self.env.get("CAELESTIA_SHELL_CONFIG")
        if explicit:
            return Path(explicit)
        candidates = [
            Path("/etc/xdg/quickshell/caelestia/shell.qml"),
            self.config_home / "quickshell/caelestia/shell.qml",
        ]
        for candidate in candidates:
            if candidate.is_file():
                return candidate
        return candidates[1]

    def _resolve_helper(self) -> Path:
        override = self.env.get("CAELESTIA_SHELL_HEALTH")
        if override:
            return Path(override)
        candidate = self.config_dir / "scripts/shell-health.sh"
        if candidate.is_file():
            return candidate
        return Path(__file__).resolve().parent / "shell-health.sh"

    def _resolve_install_dir(self) -> Path:
        state_candidate = self.config_home / "quickshell/caelestia"
        for candidate in (state_candidate, self.config_dir):
            if (candidate / ".current_commit").exists() or (candidate / ".current_version").exists():
                return candidate
        return state_candidate

    def which(self, name: str) -> str | None:
        return shutil.which(name, path=self.env.get("PATH") or os.defpath)

    def run(self, argv: list[str], timeout: float = CMD_TIMEOUT, env_extra: dict | None = None) -> RunResult:
        env = self.env if not env_extra else {**self.env, **env_extra}
        try:
            proc = subprocess.run(
                argv,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=timeout,
                env=env,
            )
            return RunResult(proc.returncode, clean(proc.stdout), clean(proc.stderr), False)
        except FileNotFoundError:
            return RunResult(127, "", f"{argv[0]}: not found", True)
        except subprocess.TimeoutExpired:
            return RunResult(124, "", f"{argv[0]}: timed out after {timeout:g}s", False)
        except OSError as exc:
            return RunResult(126, "", f"{argv[0]}: {exc}", False)

    def systemctl(self, *args: str, timeout: float = CMD_TIMEOUT) -> RunResult:
        return self.run(["systemctl", "--user", *args], timeout=timeout)

    def unit_properties(self, unit: str) -> dict[str, str] | None:
        result = self.systemctl(
            "show",
            unit,
            "--property=LoadState,UnitFileState,ActiveState,SubState,Result,FragmentPath",
        )
        if result.returncode != 0:
            return None
        props: dict[str, str] = {}
        for line in result.stdout.splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                props[key.strip()] = value.strip()
        return props or None

    def read(self, path: Path) -> str:
        try:
            return path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return ""

    def state(self, name: str) -> str:
        return self.read(self.health_dir / name).strip()

    def is_safe_mode(self) -> bool:
        return (self.health_dir / "safe-mode").exists()

    def runtime_dir(self) -> Path | None:
        value = self.env.get("XDG_RUNTIME_DIR")
        return Path(value) if value else None

    def fallback_runtime_dir(self) -> Path:
        return self.health_dir / "run"

    def _proc_pids(self) -> list[int]:
        try:
            return [int(name) for name in os.listdir(self.proc_root) if name.isdigit()]
        except OSError:
            return []

    def _cmdline_of(self, pid: int) -> list[str]:
        try:
            raw = (self.proc_root / str(pid) / "cmdline").read_bytes()
        except OSError:
            return []
        return [part.decode("utf-8", "replace") for part in raw.split(b"\0") if part]

    def shell_pid(self) -> int | None:
        if self._shell_pid_loaded:
            return self._shell_pid
        self._shell_pid_loaded = True
        override = self.env.get("CAELESTIA_DOCTOR_SHELL_PID")
        if override:
            self._shell_pid = int(override) if override.isdigit() else None
            return self._shell_pid
        target = str(self.shell_config)
        pgrep = self.which("pgrep")
        if pgrep:
            pattern = f"(quickshell|qs).*{re.escape(target)}"
            result = self.run([pgrep, "-f", pattern])
            for line in result.stdout.splitlines():
                line = line.strip()
                if line.isdigit():
                    self._shell_pid = int(line)
                    return self._shell_pid
        for pid in self._proc_pids():
            argv = self._cmdline_of(pid)
            if not argv:
                continue
            joined = " ".join(argv)
            if target not in argv and target not in joined:
                continue
            exe = os.path.basename(argv[0])
            if exe in ("quickshell", "qs") or any("quickshell" in arg or arg == "qs" for arg in argv):
                self._shell_pid = pid
                return pid
        self._shell_pid = None
        return None

    def shell_environ(self, pid: int | None = None) -> dict[str, str] | None:
        pid = pid if pid is not None else self.shell_pid()
        if pid is None:
            return None
        try:
            raw = (self.proc_root / str(pid) / "environ").read_bytes()
        except OSError:
            return None
        env: dict[str, str] = {}
        for entry in raw.split(b"\0"):
            if b"=" not in entry:
                continue
            key, value = entry.split(b"=", 1)
            env[key.decode("utf-8", "replace")] = value.decode("utf-8", "replace")
        return env

    def live_facts(self) -> dict | None:
        if self._live_loaded:
            return self._live
        self._live_loaded = True
        inline = self.env.get("CAELESTIA_DOCTOR_LIVE")
        if inline:
            try:
                data = json.loads(inline)
            except ValueError:
                data = None
            if isinstance(data, dict):
                self._live = data
                return self._live
        explicit = bool(getattr(self.args, "live", None))
        try:
            raw = self.live_path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return None
        try:
            data = json.loads(raw)
        except ValueError:
            return None
        if not isinstance(data, dict):
            return None
        if not explicit and self.shell_pid() is None:
            return None
        self._live = data
        return self._live

    def journal_tail(self, lines: int = 200) -> str:
        if not self.which("journalctl"):
            return ""
        result = self.run(
            ["journalctl", "--user", "-u", self.unit, "-n", str(lines), "--no-pager", "-o", "cat"],
            timeout=JOURNAL_TIMEOUT,
        )
        return result.stdout

    def os_release(self) -> dict[str, str]:
        if self._os_release_loaded:
            return self._os_release
        self._os_release_loaded = True
        path = Path(self.env.get("CAELESTIA_DOCTOR_OS_RELEASE") or "/etc/os-release")
        data: dict[str, str] = {}
        try:
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                if "=" not in line or line.lstrip().startswith("#"):
                    continue
                key, value = line.split("=", 1)
                data[key.strip()] = value.strip().strip('"').strip("'")
        except OSError:
            pass
        self._os_release = data
        return data

    def distro_family(self) -> str:
        rel = self.os_release()
        ident = f"{rel.get('ID', '')} {rel.get('ID_LIKE', '')}".lower()
        if "arch" in ident:
            return "arch"
        if any(name in ident for name in ("fedora", "rhel", "centos")):
            return "fedora"
        if any(name in ident for name in ("debian", "ubuntu")):
            return "debian"
        return ""

    def package_command(self, packages: list[tuple[str, str, str]]) -> str:
        family = self.distro_family()
        if not family:
            return ""
        names: list[str] = []
        for arch, fedora, debian in packages:
            name = {"arch": arch, "fedora": fedora, "debian": debian}[family]
            if name and name not in names:
                names.append(name)
        if not names:
            return ""
        if family == "arch":
            return "sudo pacman -S --needed " + " ".join(names)
        if family == "fedora":
            return "sudo dnf install " + " ".join(names)
        return "sudo apt install " + " ".join(names)


# ── shared helpers ────────────────────────────────────────────────────────────────


def crash_folders(ctx: Context) -> list[tuple[float, Path]]:
    try:
        entries = list(ctx.crashes_dir.iterdir())
    except OSError:
        return []
    folders: list[tuple[float, Path]] = []
    for entry in entries:
        if not entry.is_dir():
            continue
        try:
            folders.append((entry.stat().st_mtime, entry))
        except OSError:
            continue
    folders.sort(key=lambda item: item[0], reverse=True)
    return folders


def default_qml_import_paths(ctx: Context) -> list[Path]:
    if str(ctx.shell_config).startswith("/etc/xdg/"):
        return [Path("/usr/lib/qt6/qml"), Path("/etc/xdg/quickshell/caelestia")]
    return [ctx.home / ".local/lib/qt6/qml", ctx.config_home / "quickshell/caelestia"]


def qml_import_paths(ctx: Context) -> list[Path]:
    paths: list[Path] = []
    raw = ctx.env.get("QML2_IMPORT_PATH", "")
    for part in raw.split(":"):
        if part:
            paths.append(Path(part))
    for path in default_qml_import_paths(ctx) + [Path("/usr/lib/qt6/qml")]:
        if path not in paths:
            paths.append(path)
    return paths


def provenance_paths(ctx: Context) -> list[Path]:
    paths: list[Path] = []
    data_dir = ctx.env.get("CAELESTIA_DATA_DIR")
    if data_dir:
        paths.append(Path(data_dir) / "build-provenance.json")
    paths.append(ctx.home / ".local/lib/caelestia/build-provenance.json")
    paths.append(Path("/usr/share/caelestia/build-provenance.json"))
    lib_dir = ctx.env.get("CAELESTIA_LIB_DIR")
    if lib_dir:
        paths.append(Path(lib_dir) / "build-provenance.json")
    return paths


def parse_version_file(text: str) -> str:
    match = re.search(r"^VERSION\s*=\s*(.+)$", text, re.MULTILINE)
    return match.group(1).strip() if match else ""


def first_qml_base(ctx: Context) -> Path | None:
    for base in qml_import_paths(ctx):
        if (base / "Caelestia/Config/qmldir").is_file():
            return base
    return None


def _norm(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", text.lower())


# ── startup ──────────────────────────────────────────────────────────────────────


@doctor_check("startup.unit", fix_kinds=("auto", "manual"))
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
            manual_fix("Reinstall the shell service", "caelestia install"),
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
            manual_fix("Reinstall the shell service", "caelestia install"),
            docs="docs/TROUBLESHOOTING.md#31-shell-doesnt-start-after-login",
        )
    if unit_state == "masked":
        return Outcome(
            "error",
            "Shell user unit is masked",
            "A masked unit cannot start until it is unmasked.",
            evidence,
            manual_fix("Unmask the shell unit", "systemctl --user unmask caelestia-shell.service && caelestia install"),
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
            manual_fix("Enable the shell unit", "systemctl --user enable caelestia-shell.service"),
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
    status = "info" if ack == "1" else "warning"
    if ack == "1":
        return Outcome("ok", f"{title} (acknowledged)", body, [f"shell-recovery: {line}", f"at: {format_when(epoch)}"])
    return Outcome(
        status,
        title,
        body,
        [f"shell-recovery: {line}", f"at: {format_when(epoch)}"],
        explicit_fix("Mark the recovery notice as seen", "ack_recovery", "caelestia doctor --fix startup.recovery"),
    )


# ── install ──────────────────────────────────────────────────────────────────────


@doctor_check("install.verify", fix_kinds=("manual",))
def check_install_verify(ctx: Context) -> Outcome:
    problems: list[str] = []
    evidence: list[str] = []
    installed = ctx.read(ctx.install_dir / ".current_commit").strip()
    if not installed:
        evidence.append(f"commit file: {ctx.install_dir / '.current_commit'} (absent or empty)")
    else:
        evidence.append(f"commit: {installed[:12]}")

    verified_version = ""
    version_file = ctx.install_dir / ".current_version"
    if installed:
        verified_version = parse_version_file(ctx.read(version_file))
        if not verified_version:
            problems.append(f"version is missing or unreadable in {version_file}")
        else:
            evidence.append(f"version: v{verified_version.lstrip('v')}")

    if installed:
        provenance = None
        for candidate in provenance_paths(ctx):
            if candidate.is_file():
                provenance = candidate
                break
        source_revision = ""
        if provenance is None:
            problems.append("build provenance is missing")
        else:
            evidence.append(f"provenance: {provenance}")
            try:
                data = json.loads(provenance.read_text(encoding="utf-8", errors="replace"))
                source_revision = str(data.get("source_revision", "")) if isinstance(data, dict) else ""
            except ValueError:
                source_revision = ""
            if not source_revision:
                problems.append(f"source revision is missing in {provenance}")
            elif source_revision not in ("unknown", "rolling"):
                if not installed.startswith(source_revision) and not source_revision.startswith(installed):
                    problems.append(f"installed commit {installed[:12]} does not match build revision {source_revision[:12]}")
            if source_revision:
                evidence.append(f"source revision: {source_revision[:12]}")

    base = first_qml_base(ctx)
    if base is None:
        searched = ", ".join(str(path) for path in qml_import_paths(ctx))
        problems.append("the Caelestia QML module is missing")
        evidence.append(f"searched: {searched}")
    else:
        evidence.append(f"QML module: {base / 'Caelestia/Config/qmldir'}")
        plugins = sorted((base / "Caelestia/Config").glob("*.so"))
        if not plugins:
            problems.append(f"no Caelestia QML plugin (.so) is installed in {base / 'Caelestia/Config'}")
        else:
            evidence.append(f"QML plugins: {', '.join(p.name for p in plugins[:3])}")

    if not installed and not problems:
        return Outcome(
            "info",
            "This install records no revision",
            "The QML module is present, but no updater state says which build it is.",
            evidence,
        )
    if problems:
        return Outcome(
            "error",
            "Install verification failed",
            problems[0] + (f" (+{len(problems) - 1} more)" if len(problems) > 1 else ""),
            evidence + [f"problem: {item}" for item in problems],
            manual_fix("Reinstall or update Caelestia", "caelestia install"),
        )
    return Outcome("ok", "Install matches its build", "Version, provenance and QML plugins agree.", evidence)


@doctor_check("install.liveness", fix_kinds=("explicit",))
def check_install_liveness(ctx: Context) -> Outcome:
    pid = ctx.shell_pid()
    if pid is not None:
        argv = ctx._cmdline_of(pid)
        return Outcome(
            "ok",
            "The shell is running",
            " ".join(argv)[:200] if argv else f"PID {pid}",
            [f"pid: {pid}"],
        )
    return Outcome(
        "warning",
        "The shell is not running",
        f"No shell process is using {ctx.shell_config}.",
        [f"config: {ctx.shell_config}"],
        explicit_fix(
            "Start the shell",
            "start_shell",
            "systemctl --user start caelestia-shell.service",
        ),
    )


@doctor_check("install.qml-libraries", fix_kinds=("manual",))
def check_install_qml_libraries(ctx: Context) -> Outcome:
    if ctx.which("ldd") is None:
        return Outcome("skipped", "ldd is not available", "The shared-library check cannot run without ldd.")
    modules = [path / "Caelestia" for path in qml_import_paths(ctx) if (path / "Caelestia").is_dir()]
    if not modules:
        return Outcome("skipped", "No installed Caelestia QML modules to check")
    libraries: list[Path] = []
    for module_dir in modules:
        libraries.extend(sorted(module_dir.rglob("libcaelestia-*.so*")))
    if not libraries:
        return Outcome("skipped", "No Caelestia QML libraries found", evidence=[str(module) for module in modules])
    missing: list[str] = []
    for library in libraries:
        if not library.is_file():
            continue
        result = ctx.run(["ldd", str(library)])
        for line in (result.stdout + "\n" + result.stderr).splitlines():
            if "=> not found" in line:
                missing.append(f"{library.name}: {line.strip()}")
    if missing:
        return Outcome(
            "error",
            "Installed QML libraries have missing shared libraries",
            missing[0],
            missing[:10],
            manual_fix("Update or rebuild Caelestia", "caelestia update"),
        )
    return Outcome("ok", "Every QML library resolves", f"Checked {plural(len(libraries), 'library')}.")


@doctor_check("install.config-path", fix_kinds=("manual",))
def check_install_config_path(ctx: Context) -> Outcome:
    package_config = Path("/etc/xdg/quickshell/caelestia/shell.qml")
    user_config = ctx.config_home / "quickshell/caelestia/shell.qml"
    if not ctx.shell_config.is_file():
        return Outcome(
            "error",
            "Shell config is missing",
            f"{ctx.shell_config} does not exist.",
            [f"config: {ctx.shell_config}"],
            manual_fix("Deploy the shell config", "caelestia install"),
        )
    if package_config.is_file() and user_config.is_file() and package_config != user_config:
        return Outcome(
            "warning",
            "Two shell configs are installed",
            f"The shell reads {ctx.shell_config}. The other copy can shadow or confuse edits.",
            [f"active: {ctx.shell_config}", f"package: {package_config}", f"user: {user_config}"],
            manual_fix(
                "Inspect both config paths",
                f"ls -l {shlex.quote(str(package_config))} {shlex.quote(str(user_config))}",
            ),
        )
    return Outcome("ok", "Shell config is in place", f"Using {ctx.shell_config}.", [f"config: {ctx.shell_config}"])


# ── environment ──────────────────────────────────────────────────────────────────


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
        try:
            fallback_info = fallback.stat()
        except OSError:
            fallback_info = None
        if (
            fallback_info is not None
            and fallback.is_dir()
            and fallback_info.st_uid == os.getuid()
            and not (fallback_info.st_mode & 0o077)
        ):
            return Outcome(
                "ok",
                "Using the state-directory runtime fallback",
                "XDG_RUNTIME_DIR is not set; the shell's private fallback directory is ready.",
                [f"fallback: {fallback}"],
            )
        return Outcome(
            "warning",
            "XDG_RUNTIME_DIR is not set",
            "The shell falls back to a private directory inside its state directory.",
            [f"fallback: {fallback}"],
            auto_fix(
                "Create the runtime fallback directory",
                "create_runtime_fallback",
                f"install -d -m 700 {shlex.quote(str(fallback))}",
            ),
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
    if info.st_uid != uid:
        return Outcome(
            "error",
            "XDG_RUNTIME_DIR is owned by another user",
            f"{runtime} is owned by uid {info.st_uid}, not {uid}.",
            evidence,
            manual_fix("Inspect the runtime directory", f"ls -ld {shlex.quote(str(runtime))}"),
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
        return Outcome("ok", "Safe mode matches the recorded state", "The safe-mode flag is present.")
    locations: list[str] = []
    shell_env = ctx.shell_environ()
    if shell_env is not None and shell_env.get("CAELESTIA_SAFE_MODE") == "1":
        locations.append("shell process environment")
    if ctx.env.get("CAELESTIA_SAFE_MODE") == "1":
        locations.append("current environment")
    if ctx.which("systemctl"):
        result = ctx.systemctl("show-environment")
        if result.returncode == 0:
            for line in result.stdout.splitlines():
                if line.strip() == "CAELESTIA_SAFE_MODE=1":
                    locations.append("systemd user manager environment")
                    break
    if not locations:
        return Outcome("ok", "CAELESTIA_SAFE_MODE is not left behind")
    if ctx.which("systemctl"):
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


@doctor_check("env.mangohud", fix_kinds=("manual",))
def check_env_mangohud(ctx: Context) -> Outcome:
    shell_env, from_shell = _shell_env_or_current(ctx)
    evidence: list[str] = [f"source: {'shell process' if from_shell else 'current environment'}"]
    mangohud = shell_env.get("MANGOHUD", "")
    preload = shell_env.get("LD_PRELOAD", "")
    injected = (mangohud not in ("", "0")) or ("mangohud" in preload.lower())
    guard = shell_env.get("DISABLE_MANGOHUD") == "1"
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
            if "DISABLE_MANGOHUD=1" in content:
                guard_in_unit = True
            break
    if injected and not guard:
        return Outcome(
            "error",
            "MangoHud is injected into the shell",
            "MangoHud is a known cause of shell crash loops on KDE. Start the shell with "
            "DISABLE_MANGOHUD=1.",
            evidence,
            manual_fix(
                "Disable MangoHud for the shell",
                "mkdir -p ~/.config/systemd/user/caelestia-shell.service.d && "
                "printf '[Service]\\nEnvironment=DISABLE_MANGOHUD=1\\n' > "
                "~/.config/systemd/user/caelestia-shell.service.d/no-mangohud.conf && "
                "systemctl --user daemon-reload && systemctl --user restart caelestia-shell.service",
            ),
            docs="docs/TROUBLESHOOTING.md#333-shell-crash-loops-when-mangohud-is-enabled-session-wide-940",
        )
    if unit_content and not guard_in_unit:
        return Outcome(
            "warning",
            "The shell unit is missing the MangoHud guard",
            "A session-wide MangoHud setup can inject itself into the shell and crash-loop it.",
            evidence,
            manual_fix(
                "Add the MangoHud guard",
                "mkdir -p ~/.config/systemd/user/caelestia-shell.service.d && "
                "printf '[Service]\\nEnvironment=DISABLE_MANGOHUD=1\\n' > "
                "~/.config/systemd/user/caelestia-shell.service.d/no-mangohud.conf && "
                "systemctl --user daemon-reload && systemctl --user restart caelestia-shell.service",
            ),
            docs="docs/TROUBLESHOOTING.md#333-shell-crash-loops-when-mangohud-is-enabled-session-wide-940",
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
    if not wayland_display and session_type.lower() != "wayland":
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


# ── config ───────────────────────────────────────────────────────────────────────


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
                manual_fix("Inspect the config path", f"ls -ld {shlex.quote(str(directory))}"),
            )
        if not os.access(directory, os.W_OK | os.X_OK):
            return Outcome(
                "warning",
                "The config directory is not writable",
                "The shell cannot save settings until the directory is writable.",
                [f"path: {directory}", f"owner: {directory.stat().st_uid}"],
                manual_fix("Fix config ownership", f'sudo chown -R "$USER" {shlex.quote(str(directory))}'),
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
                manual_fix("Fix config ownership", f'sudo chown -R "$USER" {shlex.quote(str(parent))}'),
            )
        evidence.append(f"directory: {directory} (will be created)")
    for path in (ctx.shell_json, ctx.tokens_json):
        if path.exists() and not os.access(path, os.W_OK):
            return Outcome(
                "warning",
                f"{path.name} is not writable",
                "The shell cannot save changes to this config file.",
                evidence + [f"file: {path}"],
                manual_fix("Fix config ownership", f'sudo chown "$USER" {shlex.quote(str(path))}'),
            )
    return Outcome("ok", "The config directory is writable", evidence=evidence)


@doctor_check("config.live-diagnostics", requires=("config.parse",), fix_kinds=("manual",))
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
    for item in diagnostics:
        if not isinstance(item, dict):
            continue
        option = str(item.get("option") or "")
        message = str(item.get("message") or "")
        entries.append(f"{option}: {message}" if option else message)
    if not entries:
        return Outcome("info", "The shell reported a config diagnostic", str(diagnostics)[:300])
    return Outcome(
        "warning",
        plural(len(entries), "config option") + " could not be read",
        entries[0],
        entries[:20],
        manual_fix("Open the config file", f"xdg-open {shlex.quote(str(ctx.shell_json))}"),
    )


# ── plugins ──────────────────────────────────────────────────────────────────────


@doctor_check("plugins.manifests", fix_kinds=("manual",))
def check_plugins_manifests(ctx: Context) -> Outcome:
    bases = [ctx.plugins_bundled_dir, ctx.plugins_user_dir]
    existing = [base for base in bases if base.is_dir()]
    if not existing:
        return Outcome("ok", "No plugin folders are installed")
    problems: list[str] = []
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
                continue
            try:
                data = json.loads(manifest.read_text(encoding="utf-8", errors="replace"))
            except ValueError:
                problems.append(f"{folder.name}: metadata.json is not valid JSON")
                continue
            if not isinstance(data, dict) or not str(data.get("id", "")).strip() or not str(data.get("name", "")).strip():
                problems.append(f"{folder.name}: metadata.json is missing an id or a name")
    if not seen:
        return Outcome("ok", "No plugins are installed", evidence=[str(base) for base in existing])
    if problems:
        first_folder = problems[0].split(":", 1)[0]
        folder_hint = next(
            (str(base / first_folder) for base in existing if (base / first_folder).is_dir()),
            str(existing[0]),
        )
        return Outcome(
            "warning",
            plural(len(problems), "plugin manifest") + " need attention",
            problems[0],
            problems[:20],
            manual_fix("Inspect the plugin folder", f"ls -l {shlex.quote(folder_hint)}"),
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
        first_id = next(iter(errors.keys()))
        if "/" in first_id:
            fix = manual_fix("Inspect the plugin folder", f"ls -l {shlex.quote(first_id)}")
        else:
            name = first_id.split(":", 1)[0]
            fix = explicit_fix(
                f"Turn off {name}",
                "disable_plugin",
                "caelestia doctor --fix plugins.load-errors",
                target=first_id,
                route="shell",
            )
    else:
        fix = manual_fix(
            "Inspect the shell log",
            f"journalctl --user -u {ctx.unit} -n 200 --no-pager",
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


# ── KDE integration ──────────────────────────────────────────────────────────────


@doctor_check("kde.workspace-tracker", fix_kinds=("manual",))
def check_kde_workspace_tracker(ctx: Context) -> Outcome:
    if ctx.which("kreadconfig6") is None or ctx.which("qdbus6") is None:
        return Outcome("skipped", "KWin configuration tools are not available")
    enabled = ctx.run(
        [
            "kreadconfig6",
            "--file",
            "kwinrc",
            "--group",
            "Plugins",
            "--key",
            "kwin_workspace_trackerEnabled",
        ]
    )
    if enabled.stdout.strip() != "true":
        return Outcome("ok", "Workspace tracker is not enabled")
    loaded = ctx.run(
        ["qdbus6", "org.kde.KWin", "/Caelestia/Workspaces", "org.freedesktop.DBus.Introspectable.Introspect"],
        timeout=2.0,
    )
    if loaded.returncode == 0:
        return Outcome("ok", "Workspace tracker effect is loaded")
    detail = "not registered by KWin"
    evidence = ["effect is enabled in kwinrc"]
    plugin = None
    for directory in (
        Path("/usr/lib/qt6/plugins/kwin/effects/plugins"),
        Path("/usr/lib64/qt6/plugins/kwin/effects/plugins"),
    ):
        candidate = directory / "kwin_workspace_tracker.so"
        if candidate.is_file():
            plugin = candidate
            evidence.append(f"plugin: {candidate}")
            try:
                blob = candidate.read_bytes().decode("latin-1", "ignore")
                match = re.search(r"EffectPluginFactory([0-9.]+)", blob)
            except OSError:
                match = None
            built = match.group(1) if match else ""
            running = ""
            kwin = ctx.which("kwin_wayland")
            if kwin:
                version = ctx.run([kwin, "--version"])
                version_match = re.search(r"([0-9]+\.[0-9]+\.[0-9]+)", version.stdout + " " + version.stderr)
                running = version_match.group(1) if version_match else ""
            if built:
                evidence.append(f"built for KWin {built}")
            if running:
                evidence.append(f"KWin {running} running")
            if built and running and built != running:
                detail = f"built for KWin {built}, KWin {running} running"
            break
    if plugin is None:
        detail = "the effect plugin is not installed"
    return Outcome(
        "error",
        "Workspace tracker effect is not loaded",
        detail,
        evidence,
        manual_fix("Update or rebuild Caelestia", "caelestia update"),
        docs="docs/TROUBLESHOOTING.md#38-workspace-tracker-effect-stops-loading-after-a-kde-update",
    )


@doctor_check("kde.legacy-services", fix_kinds=("explicit",))
def check_kde_legacy_services(ctx: Context) -> Outcome:
    names = ("qs-kwin-bridge.service", "kde-material-you-colors.service")
    offenders: list[tuple[str, list[str]]] = []
    for name in names:
        properties = ctx.unit_properties(name) if ctx.which("systemctl") else None
        if properties is None:
            unit_file = ctx.config_home / "systemd/user" / name
            if ctx.which("systemctl") is None and unit_file.is_file():
                offenders.append((name, [f"unit file: {unit_file}"]))
            continue
        load = properties.get("LoadState", "")
        active = properties.get("ActiveState", "")
        unit_state = properties.get("UnitFileState", "")
        if load == "not-found":
            continue
        if active in ("active", "activating", "reloading") or unit_state in ("enabled", "enabled-runtime"):
            offenders.append(
                (name, [f"{name}: active={active or 'unknown'} unit={unit_state or 'unknown'}"])
            )
    autostart = ctx.config_home / "autostart/kde-material-you-colors.desktop"
    if autostart.is_file():
        offenders.append(("kde-material-you-colors.service", [f"autostart entry: {autostart}"]))
    if not offenders:
        return Outcome("ok", "No legacy Caelestia services are running")
    service = offenders[0][0]
    evidence = [line for _, lines in offenders for line in lines]
    return Outcome(
        "warning",
        "A legacy Caelestia service is still active",
        f"{service} is retired; the installer removes it because it fights the shell's own theming.",
        evidence,
        explicit_fix(
            f"Disable {service}",
            "disable_legacy_service",
            "caelestia doctor --fix kde.legacy-services",
            target=service,
        ),
        docs="docs/TROUBLESHOOTING.md#71-legacy-qs-kwin-bridge-service",
    )


@doctor_check("kde.wayland-desktop", fix_kinds=("manual",))
def check_kde_wayland_desktop(ctx: Context) -> Outcome:
    desktop_file = ctx.data_home / "applications/quickshell.desktop"
    required = ("zkde_screencast_unstable_v1", "org_kde_plasma_window_management")
    if not desktop_file.is_file():
        return Outcome(
            "warning",
            "Quickshell's Wayland interface declaration is missing",
            "Window previews and screencasting need the desktop entry that requests them.",
            [f"missing: {desktop_file}"],
            manual_fix("Recreate the desktop entry", "caelestia install"),
            docs="docs/TROUBLESHOOTING.md#33-window-thumbnails--screencast-not-working",
        )
    content = ctx.read(desktop_file)
    line = ""
    for candidate in content.splitlines():
        if candidate.startswith("X-KDE-Wayland-Interfaces="):
            line = candidate
            break
    missing = [item for item in required if item not in line]
    if missing:
        return Outcome(
            "warning",
            "Quickshell's Wayland interface declaration is incomplete",
            f"Missing: {', '.join(missing)}.",
            [f"file: {desktop_file}", f"interfaces: {line or '(none)'}"],
            manual_fix("Recreate the desktop entry", "caelestia install"),
            docs="docs/TROUBLESHOOTING.md#33-window-thumbnails--screencast-not-working",
        )
    return Outcome("ok", "Quickshell's Wayland interface declaration is in place", evidence=[f"file: {desktop_file}"])


@doctor_check("kde.lock-screen", fix_kinds=("manual",))
def check_kde_lock_screen(ctx: Context) -> Outcome:
    installed = [
        path
        for path in (
            ctx.data_home / "plasma/shells/caelestia.desktop/contents/lockscreen/LockScreen.qml",
            Path("/usr/share/plasma/shells/caelestia.desktop/contents/lockscreen/LockScreen.qml"),
        )
        if path.is_file()
    ]
    if not installed:
        return Outcome("ok", "Caelestia lock screen is not installed")
    if ctx.which("kreadconfig6") is None:
        return Outcome("skipped", "kreadconfig6 is not available", "The lock screen settings cannot be read.")
    shell_package = ctx.run(
        ["kreadconfig6", "--file", "plasmashellrc", "--group", "Shell", "--key", "ShellPackage"]
    ).stdout.strip()
    greeter_theme = ctx.run(
        ["kreadconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--key", "Theme"]
    ).stdout.strip()
    problems: list[str] = []
    evidence = [f"installed: {installed[0]}", f"ShellPackage: {shell_package or '(unset)'}"]
    command = ""
    if shell_package != "caelestia.desktop":
        problems.append("the Plasma shell package is not caelestia.desktop")
        command = "caelestia install"
    if greeter_theme:
        problems.append(f"a greeter theme override is still set ({greeter_theme})")
        if not command:
            command = "kwriteconfig6 --file kscreenlockerrc --group Greeter --key Theme --delete"
        evidence.append(f"Greeter Theme: {greeter_theme}")
    if problems:
        return Outcome(
            "warning",
            "The lock screen settings were reset",
            problems[0] + "; a KDE update can do this, and the shell repairs it on next start.",
            evidence,
            manual_fix("Reapply the lock screen setup", command),
            docs="docs/TROUBLESHOOTING.md#76-the-login-screen-plasma-login-and-sddm",
        )
    return Outcome("ok", "Lock screen settings are intact", evidence=evidence)


# ── dependencies ─────────────────────────────────────────────────────────────────

# (display, binary candidates, (arch, fedora, debian), feature, required)
TOOL_REQUIREMENTS = (
    ("quickshell", ("quickshell", "qs"), ("quickshell", "quickshell", "quickshell"), "the shell itself", True),
    ("python3", ("python3",), ("python", "python3", "python3"), "helper scripts", True),
    ("bash", ("bash",), ("bash", "bash", "bash"), "startup and helper scripts", True),
    ("jq", ("jq",), ("jq", "jq", "jq"), "script JSON handling", False),
    ("matugen", ("matugen",), ("matugen", "matugen", "matugen"), "colour scheme generation", False),
    ("cliphist", ("cliphist",), ("cliphist", "cliphist", "cliphist"), "clipboard history", False),
    ("wl-copy", ("wl-copy",), ("wl-clipboard", "wl-clipboard", "wl-clipboard"), "clipboard copy", False),
    ("wl-paste", ("wl-paste",), ("wl-clipboard", "wl-clipboard", "wl-clipboard"), "clipboard history and paste", False),
    ("inotifywait", ("inotifywait",), ("inotify-tools", "inotify-tools", "inotify-tools"), "file watching", False),
    ("ffmpeg", ("ffmpeg",), ("ffmpeg", "ffmpeg", "ffmpeg"), "screen recording", False),
    ("gpu-screen-recorder", ("gpu-screen-recorder",), ("gpu-screen-recorder", "gpu-screen-recorder", "gpu-screen-recorder"),
     "GPU screen recording", False),
    ("spectacle", ("spectacle",), ("spectacle", "spectacle", "spectacle"), "screenshots", False),
    ("ddcutil", ("ddcutil",), ("ddcutil", "ddcutil", "ddcutil"), "monitor brightness", False),
    ("tesseract", ("tesseract",), ("tesseract", "tesseract", "tesseract"), "text recognition", False),
    ("notify-send", ("notify-send",), ("libnotify", "libnotify", "libnotify-bin"), "script notifications", False),
)


@doctor_check("deps.tools", fix_kinds=("manual",))
def check_deps_tools(ctx: Context) -> Outcome:
    missing_required: list[str] = []
    missing_optional: list[str] = []
    evidence: list[str] = []
    packages: list[tuple[str, str, str]] = []
    family = ctx.distro_family()
    for display, binaries, package_names, feature, required in TOOL_REQUIREMENTS:
        if any(ctx.which(binary) for binary in binaries):
            continue
        packages.append(package_names)
        (missing_required if required else missing_optional).append(display)
        package_hint = {
            "arch": package_names[0],
            "fedora": package_names[1],
            "debian": package_names[2],
        }.get(family) or "/".join(package_names)
        evidence.append(f"{display}: {feature} (package: {package_hint})")
    if not missing_required and not missing_optional:
        return Outcome("ok", "Every checked tool is installed")
    command = ctx.package_command(packages)
    fix = manual_fix("Install the missing tools", command) if command else None
    if missing_required:
        title = plural(len(missing_required), "required tool") + " missing"
        detail = "Missing: " + ", ".join(missing_required)
        if missing_optional:
            detail += f"; also optional: {', '.join(missing_optional)}"
        return Outcome("error", title, detail, evidence, fix)
    return Outcome(
        "warning",
        plural(len(missing_optional), "optional tool") + " missing",
        "Missing: " + ", ".join(missing_optional),
        evidence,
        fix,
    )


FONT_REQUIREMENTS = (
    ("Material Symbols Rounded", "materialsymbolsrounded", "icons"),
    ("JetBrainsMono Nerd Font", "jetbrainsmononerd", "terminal and code glyphs"),
    ("Noto Color Emoji", "notocoloremoji", "colour emoji"),
)


@doctor_check("deps.fonts", fix_kinds=("manual",))
def check_deps_fonts(ctx: Context) -> Outcome:
    if ctx.which("fc-match") is None:
        return Outcome("skipped", "fontconfig is not available", "The installed fonts cannot be checked.")
    missing: list[str] = []
    evidence: list[str] = []
    for family, expected, feature in FONT_REQUIREMENTS:
        result = ctx.run(["fc-match", "-f", "%{family}", family])
        actual = result.stdout.strip()
        if expected in _norm(actual):
            evidence.append(f"{family}: {actual or 'present'}")
            continue
        missing.append(family)
        evidence.append(f"{family}: got {actual or 'nothing'} ({feature})")
    if not missing:
        return Outcome("ok", "The required fonts are installed", evidence=evidence)
    command = ""
    if ctx.distro_family() == "arch":
        packages = {
            "Material Symbols Rounded": "ttf-material-symbols-variable",
            "JetBrainsMono Nerd Font": "ttf-jetbrains-mono-nerd",
            "Noto Color Emoji": "noto-fonts-emoji",
        }
        command = "sudo pacman -S --needed " + " ".join(packages[name] for name in missing if name in packages)
    return Outcome(
        "warning",
        plural(len(missing), "font") + " missing",
        "Missing: " + ", ".join(missing) + ". Icons or text may fall back to another font.",
        evidence,
        manual_fix("Install the missing fonts", command) if command else None,
    )


# ── services ─────────────────────────────────────────────────────────────────────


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
    if properties is None or properties.get("LoadState") == "not-found":
        if ctx.which("cliphist") or ctx.which("wl-paste"):
            return Outcome(
                "warning",
                "Clipboard history service is not installed",
                "Clipboard history tools are present, but cliphist.service is missing.",
                ["cliphist.service: not found"],
                manual_fix("Reinstall the shell services", "caelestia install"),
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


@doctor_check("services.ydotoold", fix_kinds=("manual",))
def check_services_ydotoold(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    properties = ctx.unit_properties("ydotoold.service")
    installed = properties is not None and properties.get("LoadState") != "not-found"
    ydotool = ctx.which("ydotool") is not None
    if not installed and not ydotool:
        return Outcome("ok", "ydotool is not installed")
    if not installed:
        return Outcome(
            "warning",
            "ydotoold service is not installed",
            "ydotool is installed for the on-screen keyboard, but its daemon unit is missing.",
            ["ydotoold.service: not found"],
            manual_fix("Reinstall the shell services", "caelestia install"),
        )
    active = properties.get("ActiveState", "")
    if active == "active":
        return Outcome("ok", "ydotoold is running")
    return Outcome(
        "warning",
        "ydotoold is not running",
        f"ydotoold.service is {active or 'inactive'}; the on-screen keyboard cannot type.",
        [f"ActiveState: {active or 'unknown'}", f"UnitFileState: {properties.get('UnitFileState', 'unknown')}"],
        manual_fix("Enable the ydotool daemon", "systemctl --user enable --now ydotoold.service"),
        docs="docs/TROUBLESHOOTING.md#73-ydotoold-on-screen-keyboard",
    )


@doctor_check("services.update-checker", fix_kinds=("manual",))
def check_services_update_checker(ctx: Context) -> Outcome:
    if ctx.which("systemctl") is None:
        return Outcome("skipped", "systemctl is not available")
    properties = ctx.unit_properties("caelestia-update-checker.timer")
    if properties is None or properties.get("LoadState") == "not-found":
        return Outcome("info", "Update checker timer is not installed", "The shell can still check for updates on its own.")
    active = properties.get("ActiveState", "")
    if active == "active":
        return Outcome("ok", "Update checker timer is active")
    return Outcome(
        "warning",
        "Update checker timer is not active",
        f"caelestia-update-checker.timer is {active or 'inactive'}.",
        [f"ActiveState: {active or 'unknown'}", f"UnitFileState: {properties.get('UnitFileState', 'unknown')}"],
        manual_fix("Enable the update checker", "systemctl --user enable --now caelestia-update-checker.timer"),
    )


# ── resources ────────────────────────────────────────────────────────────────────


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
            manual_fix("Find large directories", "du -xh --max-depth=1 ~ 2>/dev/null | sort -h | tail -n 10"),
        )
    if worst_free < DISK_WARNING_BYTES:
        return Outcome(
            "warning",
            "Disk space is low",
            f"Less than {DISK_WARNING_BYTES // (1024 ** 3)} GiB is free.",
            evidence,
            manual_fix("Find large directories", "du -xh --max-depth=1 ~ 2>/dev/null | sort -h | tail -n 10"),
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
        manual_fix("Open the shell log", f"journalctl --user -u {ctx.unit} -n 200 --no-pager"),
    )


# ── fix actions ──────────────────────────────────────────────────────────────────


def _doctor_reset_failed_units(ctx: Context, target: str) -> tuple[bool, str]:
    units = [unit for unit in target.split(",") if unit]
    if not units:
        units = [ctx.unit]
    if any(not SERVICE_RE.match(unit) for unit in units):
        return False, f"Refusing to reset an unexpected unit name: {target}"
    result = ctx.systemctl("reset-failed", *units)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Reset the failed state of {', '.join(units)}"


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
    if not ctx.which("systemctl"):
        return False, "systemctl is not available"
    result = ctx.systemctl("unset-environment", "CAELESTIA_SAFE_MODE")
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, "Removed the stale CAELESTIA_SAFE_MODE from the user manager"


def _run_helper(ctx: Context, *args: str) -> RunResult:
    return ctx.run(["bash", str(ctx.helper), *args], timeout=10.0)


def _doctor_ack_recovery(ctx: Context, target: str) -> tuple[bool, str]:
    result = _run_helper(ctx, "ack")
    if result.returncode != 0:
        return False, result.stderr.strip() or f"shell-health.sh exited with status {result.returncode}"
    return True, "Marked the recovery notice as seen"


def _doctor_clear_record(ctx: Context, target: str) -> tuple[bool, str]:
    result = _run_helper(ctx, "clear")
    if result.returncode != 0:
        return False, result.stderr.strip() or f"shell-health.sh exited with status {result.returncode}"
    return True, "Cleared the start and crash record"


def _restart_unit(ctx: Context) -> tuple[bool, str]:
    if not ctx.which("systemctl"):
        return False, "systemctl is not available"
    result = ctx.systemctl("restart", ctx.unit)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Restarted {ctx.unit}"


def _doctor_safe_mode_off(ctx: Context, target: str) -> tuple[bool, str]:
    result = _run_helper(ctx, "safe-mode", "off")
    if result.returncode != 0:
        return False, result.stderr.strip() or f"shell-health.sh exited with status {result.returncode}"
    if not ctx.which("systemctl"):
        return False, "Safe mode was cleared, but systemctl is not available to restart the shell"
    ctx.systemctl("unset-environment", "CAELESTIA_SAFE_MODE")
    ctx.systemctl("reset-failed", ctx.unit)
    return _restart_unit(ctx)


def _doctor_safe_mode_on(ctx: Context, target: str) -> tuple[bool, str]:
    result = _run_helper(ctx, "safe-mode", "on")
    if result.returncode != 0:
        return False, result.stderr.strip() or f"shell-health.sh exited with status {result.returncode}"
    if not ctx.which("systemctl"):
        return True, "Safe mode is on; restart the shell to apply it"
    ctx.systemctl("reset-failed", ctx.unit)
    return _restart_unit(ctx)


def _doctor_start_shell(ctx: Context, target: str) -> tuple[bool, str]:
    if not ctx.which("systemctl"):
        return False, "systemctl is not available"
    result = ctx.systemctl("start", ctx.unit)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Started {ctx.unit}"


def _doctor_restart_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_RESTART_SERVICES:
        return False, f"Refusing to restart an unexpected service: {target}"
    result = ctx.systemctl("restart", target)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Restarted {target}"


def _doctor_enable_start_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_ENABLE_SERVICES:
        return False, f"Refusing to enable an unexpected service: {target}"
    ctx.systemctl("reset-failed", target)
    result = ctx.systemctl("enable", "--now", target)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Enabled and started {target}"


def _doctor_disable_legacy_service(ctx: Context, target: str) -> tuple[bool, str]:
    if target not in ALLOWED_LEGACY_SERVICES:
        return False, f"Refusing to disable an unexpected service: {target}"
    result = ctx.systemctl("disable", "--now", target)
    if result.returncode != 0:
        return False, result.stderr.strip() or f"systemctl exited with status {result.returncode}"
    return True, f"Disabled {target}"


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
    "disable_legacy_service": _doctor_disable_legacy_service,
}

SHELL_ACTIONS: dict[str, Callable[[Context, str], tuple[bool, str]]] = {
    "disable_plugin": _shell_disable_plugin,
}


# ── runner ───────────────────────────────────────────────────────────────────────


def check_failed(spec: CheckSpec, exc: BaseException) -> Outcome:
    return Outcome(
        "error",
        f"{spec.id} failed to run",
        f"The check raised {type(exc).__name__}: {exc}",
    )


def eval_check(spec: CheckSpec, ctx: Context) -> Outcome:
    try:
        result = spec.func(ctx)
        if not isinstance(result, Outcome):
            return Outcome("error", f"{spec.id} returned no result")
        return result
    except Exception as exc:  # a broken check must not take the run down
        return check_failed(spec, exc)


def _run_level(ctx: Context, specs: list[CheckSpec]) -> dict[str, Outcome]:
    results: dict[str, Outcome] = {}
    if not specs:
        return results
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=max(1, min(8, len(specs))))
    futures = {pool.submit(eval_check, spec, ctx): spec for spec in specs}
    try:
        for future, spec in futures.items():
            try:
                results[spec.id] = future.result(timeout=spec.timeout)
            except concurrent.futures.TimeoutError:
                results[spec.id] = Outcome(
                    "error",
                    f"{spec.id} timed out",
                    f"The check did not finish within {spec.timeout:g}s.",
                )
            except Exception as exc:
                results[spec.id] = check_failed(spec, exc)
    finally:
        pool.shutdown(wait=False, cancel_futures=True)
    return results


def run_checks(ctx: Context, specs: list[CheckSpec]) -> list[tuple[CheckSpec, Outcome]]:
    results: dict[str, Outcome] = {}
    remaining = list(specs)
    selected_ids = {spec.id for spec in specs}
    while remaining:
        ready = [
            spec
            for spec in remaining
            if all(req in results or req not in selected_ids for req in spec.requires)
        ]
        if not ready:
            ready = [remaining[0]]
        level = _run_level(ctx, ready)
        for spec in ready:
            outcome = level[spec.id]
            blockers = [
                req
                for req in spec.requires
                if req in results and results[req].status in ("error", "warning")
            ]
            if blockers:
                outcome = Outcome(
                    "skipped",
                    f"Blocked by {', '.join(blockers)}",
                    f"Fix {', '.join(blockers)} first; this check is a symptom of it.",
                    outcome.evidence,
                    None,
                    blockers,
                    False,
                    outcome.docs,
                )
            results[spec.id] = outcome
        remaining = [spec for spec in remaining if spec.id not in results]
    return [(spec, results[spec.id]) for spec in specs]


def apply_fix(ctx: Context, spec: CheckSpec, outcome: Outcome, dry_run: bool = False) -> tuple[bool, str, Outcome]:
    if outcome.status in ("ok", "info"):
        return False, f"{spec.id} is already ok", outcome
    fix = outcome.fix
    if fix is None:
        return False, f"No fix is available for {spec.id}", outcome
    if fix.kind == "manual":
        hint = f"; run: {fix.command}" if fix.command else ""
        return False, f"{spec.id} needs a manual fix{hint}", outcome
    if fix.kind not in ("auto", "explicit"):
        return False, f"Refusing unknown fix kind: {fix.kind}", outcome
    if fix.route == "doctor":
        handler = DOCTOR_ACTIONS.get(fix.action)
    elif fix.route == "shell":
        handler = SHELL_ACTIONS.get(fix.action)
    else:
        handler = None
    if handler is None:
        return False, f"Refusing unknown fix action for {spec.id}: {fix.route}/{fix.action}", outcome
    if dry_run:
        return True, f"Would apply: {fix.label}", outcome
    try:
        changed, message = handler(ctx, fix.target)
    except Exception as exc:
        changed, message = False, f"{type(exc).__name__}: {exc}"
    if not changed:
        return False, message, outcome
    fresh = Context(ctx.args)
    if fix.route == "shell":
        # The shell updates its live facts file; do not re-read the snapshot taken before
        # the fix from this process's environment.
        fresh.env.pop("CAELESTIA_DOCTOR_LIVE", None)
    rechecked = eval_check(spec, fresh)
    if fix.route == "shell" and rechecked.status in ("error", "warning"):
        # The shell writes its live facts on its own event loop; give that write a moment
        # to land before deciding the fix did not take.
        for _ in range(5):
            time.sleep(0.1)
            fresh = Context(ctx.args)
            fresh.env.pop("CAELESTIA_DOCTOR_LIVE", None)
            rechecked = eval_check(spec, fresh)
            if rechecked.status not in ("error", "warning"):
                break
    if rechecked.status in ("ok", "info"):
        rechecked.fixed = True
    return True, message, rechecked


def build_summary(results: list[tuple[CheckSpec, Outcome]]) -> dict[str, int]:
    summary = {"ok": 0, "info": 0, "warning": 0, "error": 0, "skipped": 0, "fixed": 0}
    for _, outcome in results:
        summary[outcome.status] = summary.get(outcome.status, 0) + 1
        if outcome.fixed:
            summary["fixed"] += 1
    return summary


def record_for(spec: CheckSpec, outcome: Outcome) -> dict:
    return {
        "id": spec.id,
        "category": spec.category,
        "title": outcome.title,
        "status": outcome.status,
        "detail": outcome.detail,
        "evidence": outcome.evidence,
        "blockedBy": outcome.blocked_by,
        "fix": outcome.fix.as_dict() if outcome.fix else None,
        "fixed": outcome.fixed,
        "docs": outcome.docs,
    }


def report_exit(results: list[tuple[CheckSpec, Outcome]], fix_targets: list[str], strict: bool) -> int:
    if fix_targets:
        by_id = {spec.id: outcome for spec, outcome in results}
        resolved = all(
            target in by_id and by_id[target].status in ("ok", "info")
            for target in fix_targets
        )
        return 0 if resolved else 1
    has_error = any(outcome.status == "error" for _, outcome in results)
    has_warning = any(outcome.status == "warning" for _, outcome in results)
    if has_error or (strict and has_warning):
        return 1
    return 0


# ── renderers ────────────────────────────────────────────────────────────────────


def render_text(
    results: list[tuple[CheckSpec, Outcome]],
    summary: dict[str, int],
    actions: list[dict],
    notes: list[str],
    verbose: bool,
    colour: bool,
) -> str:
    lines: list[str] = ["Caelestia doctor"]
    last_category = None
    for spec, outcome in results:
        if spec.category != last_category:
            if last_category is not None:
                lines.append("")
            lines.append(spec.category)
            last_category = spec.category
        symbol = SYMBOLS.get(outcome.status, "?")
        if colour:
            symbol = f"{COLOURS.get(outcome.status, '')}{symbol}{RESET}"
        suffix = " (fixed)" if outcome.fixed else ""
        lines.append(f"  {symbol} {outcome.title}{suffix}")
        show_detail = verbose or outcome.status not in ("ok",)
        if outcome.detail and show_detail:
            lines.append(f"      {outcome.detail}")
        if outcome.fix and outcome.status not in ("ok", "info", "skipped"):
            label = outcome.fix.label
            if outcome.fix.command:
                label += f" — {outcome.fix.command}"
            lines.append(f"      Fix: {label}")
        if outcome.blocked_by:
            lines.append(f"      Blocked by: {', '.join(outcome.blocked_by)}")
        if verbose:
            for item in outcome.evidence:
                lines.append(f"      · {item}")
    if actions:
        lines.append("")
        for action in actions:
            marker = "would" if action.get("dryRun") else ("fixed" if action.get("changed") else "note")
            lines.append(f"  {action['id']}: {marker}: {action['message']}")
    if notes:
        lines.append("")
        lines.extend(f"  {note}" for note in notes)
    lines.append("")
    parts = [
        plural(summary["error"], "error"),
        plural(summary["warning"], "warning"),
        f"{summary['ok']} ok",
    ]
    if summary["info"]:
        parts.append(f"{summary['info']} note" + ("s" if summary["info"] != 1 else ""))
    if summary["skipped"]:
        parts.append(f"{summary['skipped']} skipped")
    if summary["fixed"]:
        parts.append(f"{summary['fixed']} fixed")
    lines.append("Summary: " + ", ".join(parts))
    return "\n".join(lines) + "\n"


def render_list() -> str:
    lines = ["Caelestia doctor checks"]
    for category in CATEGORY_ORDER:
        specs = [spec for spec in CHECKS if spec.category == category]
        if not specs:
            continue
        lines.append(category)
        for spec in specs:
            details = []
            if spec.fix_kinds:
                details.append("fix: " + "/".join(spec.fix_kinds))
            if spec.requires:
                details.append("after: " + ", ".join(spec.requires))
            suffix = f"  ({'; '.join(details)})" if details else ""
            lines.append(f"  {spec.id}{suffix}")
    return "\n".join(lines) + "\n"


# ── CLI ──────────────────────────────────────────────────────────────────────────


def select_specs(tokens: list[str], categories: list[str]) -> tuple[list[CheckSpec], str]:
    if not tokens and not categories:
        return list(CHECKS), ""
    selected: list[CheckSpec] = []
    for token in tokens:
        matched = [
            spec
            for spec in CHECKS
            if spec.id == token
            or spec.id.startswith(token + ".")
            or token.lower() in (spec.id.lower(), spec.category.lower())
        ]
        if not matched:
            return [], f"Unknown check or category: {token}"
        for spec in matched:
            if spec not in selected:
                selected.append(spec)
    for category in categories:
        matched = [spec for spec in CHECKS if spec.category.lower() == category.lower()]
        if not matched:
            return [], f"Unknown category: {category}"
        for spec in matched:
            if spec not in selected:
                selected.append(spec)
    order = {spec.id: index for index, spec in enumerate(CHECKS)}
    selected.sort(key=lambda spec: order[spec.id])
    return selected, ""


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="caelestia doctor",
        description="Diagnose the Caelestia shell and fix the problems the shell owns.",
        epilog="Exit codes: 0 healthy (or every requested fix resolved), 1 errors remain "
        "(warnings fail with --strict), 2 usage or engine failure.",
    )
    parser.add_argument("checks", nargs="*", help="check ids or category names to run (default: all)")
    parser.add_argument("--category", action="append", default=[], metavar="CAT", help="limit to a category")
    parser.add_argument("--json", action="store_true", help="emit one JSON document on stdout")
    parser.add_argument("--verbose", "-v", action="store_true", help="include evidence for every check")
    parser.add_argument("--list", action="store_true", help="list checks and exit")
    parser.add_argument("--fix", action="extend", nargs="+", metavar="ID", default=[],
                        help="apply the named check's fix, then re-check it")
    parser.add_argument("--auto-fix", action="store_true", help="apply the safe automatic fixes")
    parser.add_argument("--no-auto-fix", action="store_true", help="skip automatic fixes")
    parser.add_argument("--dry-run", action="store_true", help="show what a fix would do without changing anything")
    parser.add_argument("--strict", action="store_true", help="treat warnings as failures in the exit code")
    parser.add_argument("--no-color", action="store_true", help="never colour human output")
    parser.add_argument("--live", metavar="PATH", help="read live shell facts from PATH")
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if args.list:
        sys.stdout.write(render_list())
        return 0
    specs, error = select_specs(args.checks, args.category)
    if error:
        print(f"caelestia doctor: {error}", file=sys.stderr)
        return 2
    for target in args.fix:
        if target not in CHECK_BY_ID:
            print(f"caelestia doctor: unknown check id for --fix: {target}", file=sys.stderr)
            return 2
    for target in args.fix:
        if CHECK_BY_ID[target] not in specs:
            specs.append(CHECK_BY_ID[target])
    ctx = Context(args)
    results = run_checks(ctx, specs)
    actions: list[dict] = []
    notes: list[str] = []

    def note(message: str) -> None:
        notes.append(message)

    if args.auto_fix:
        candidates = [
            (spec, outcome)
            for spec, outcome in results
            if outcome.fix is not None
            and outcome.fix.kind == "auto"
            and outcome.status in ("warning", "error")
        ]
        if args.dry_run:
            for spec, outcome in candidates:
                changed, message, _ = apply_fix(ctx, spec, outcome, dry_run=True)
                actions.append({"id": spec.id, "changed": changed, "dryRun": True, "message": message})
        else:
            disabled = args.no_auto_fix or ctx.env.get("CAELESTIA_DOCTOR_AUTOFIX") == "0"
            if disabled:
                note("Auto-fix is disabled; nothing was changed.")
            elif ctx.is_safe_mode():
                note("Auto-fix is skipped in safe mode; nothing was changed.")
            else:
                updated = {spec.id: outcome for spec, outcome in results}
                for spec, outcome in candidates:
                    changed, message, new_outcome = apply_fix(ctx, spec, outcome)
                    if changed:
                        updated[spec.id] = new_outcome
                    actions.append({"id": spec.id, "changed": changed, "dryRun": False, "message": message})
                results = [(spec, updated[spec.id]) for spec, _ in results]

    if args.fix:
        by_id = {spec.id: (spec, outcome) for spec, outcome in results}
        for target in args.fix:
            spec, outcome = by_id[target]
            changed, message, new_outcome = apply_fix(ctx, spec, outcome, dry_run=args.dry_run)
            if args.dry_run:
                actions.append({"id": target, "changed": changed, "dryRun": True, "message": message})
            else:
                actions.append({"id": target, "changed": changed, "dryRun": False, "message": message})
                if changed:
                    by_id[target] = (spec, new_outcome)
        results = [(spec, by_id[spec.id][1]) for spec, _ in results]

    summary = build_summary(results)
    exit_code = report_exit(results, args.fix, args.strict)
    if args.json:
        document = {
            "schema": SCHEMA,
            "generatedAt": int(time.time()),
            "mode": "fix" if (args.fix or args.auto_fix) else "scan",
            "summary": summary,
            "checks": [record_for(spec, outcome) for spec, outcome in results],
        }
        if args.dry_run:
            document["dryRun"] = True
        if actions:
            document["actions"] = actions
        if notes:
            document["notes"] = notes
        sys.stdout.write(json.dumps(document, indent=2, sort_keys=False) + "\n")
        for action in actions:
            if not action["changed"]:
                print(f"{action['id']}: {action['message']}", file=sys.stderr)
        return exit_code
    colour = (not args.no_color) and sys.stdout.isatty()
    sys.stdout.write(render_text(results, summary, actions, notes, args.verbose, colour))
    return exit_code


if __name__ == "__main__":
    sys.exit(main())
