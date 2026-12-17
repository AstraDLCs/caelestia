"""Paths and system context a check reads, resolved in one place."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import threading
from pathlib import Path

from .model import CMD_TIMEOUT, JOURNAL_TIMEOUT, RunResult, clean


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
        # Checks run in parallel on one Context; these caches must load once, not race.
        self._shell_pid_lock = threading.Lock()
        self._live_lock = threading.Lock()
        self._os_release_lock = threading.Lock()

    def _resolve_shell_config(self) -> Path:
        explicit = self.env.get("CAELESTIA_SHELL_CONFIG")
        if explicit:
            return Path(explicit)
        candidates = [
            Path("/etc/xdg/quickshell/caelestia/shell.qml"),
            self.home / ".config/quickshell/caelestia/shell.qml",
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
        return Path(__file__).resolve().parent.parent / "shell-health.sh"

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

    def cmdline_of(self, pid: int) -> list[str]:
        try:
            raw = (self.proc_root / str(pid) / "cmdline").read_bytes()
        except OSError:
            return []
        return [part.decode("utf-8", "replace") for part in raw.split(b"\0") if part]

    def shell_pid(self) -> int | None:
        with self._shell_pid_lock:
            if not self._shell_pid_loaded:
                self._shell_pid = self._find_shell_pid()
                self._shell_pid_loaded = True
            return self._shell_pid

    def _find_shell_pid(self) -> int | None:
        override = self.env.get("CAELESTIA_DOCTOR_SHELL_PID")
        if override:
            return int(override) if override.isdigit() else None
        target = str(self.shell_config)
        pgrep = self.which("pgrep")
        if pgrep:
            pattern = f"(quickshell|qs).*{re.escape(target)}"
            result = self.run([pgrep, "-f", pattern])
            for line in result.stdout.splitlines():
                line = line.strip()
                if line.isdigit():
                    return int(line)
        for pid in self._proc_pids():
            argv = self.cmdline_of(pid)
            if not argv:
                continue
            joined = " ".join(argv)
            if target not in argv and target not in joined:
                continue
            exe = os.path.basename(argv[0])
            if exe in ("quickshell", "qs") or any("quickshell" in arg or arg == "qs" for arg in argv):
                return pid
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
        with self._live_lock:
            if not self._live_loaded:
                self._live = self._load_live_facts()
                self._live_loaded = True
            return self._live

    def _load_live_facts(self) -> dict | None:
        inline = self.env.get("CAELESTIA_DOCTOR_LIVE")
        if inline:
            try:
                data = json.loads(inline)
            except ValueError:
                data = None
            if isinstance(data, dict):
                return data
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
        return data

    def journal_tail(self, lines: int = 200) -> str:
        if not self.which("journalctl"):
            return ""
        result = self.run(
            ["journalctl", "--user", "-u", self.unit, "-n", str(lines), "--no-pager", "-o", "cat"],
            timeout=JOURNAL_TIMEOUT,
        )
        return result.stdout

    def os_release(self) -> dict[str, str]:
        with self._os_release_lock:
            if not self._os_release_loaded:
                self._os_release = self._load_os_release()
                self._os_release_loaded = True
            return self._os_release

    def _load_os_release(self) -> dict[str, str]:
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
    return [ctx.home / ".local/lib/qt6/qml", ctx.home / ".config/quickshell/caelestia"]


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


def norm_text(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", text.lower())
