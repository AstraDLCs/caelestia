"""Install verification, liveness, QML libraries and config path checks."""

from __future__ import annotations

import json
import shlex
from pathlib import Path

from ..context import (
    Context,
    first_qml_base,
    parse_version_file,
    provenance_paths,
    qml_import_paths,
)
from ..model import Outcome, doctor_check, explicit_fix, manual_fix, plural


@doctor_check("install.verify", fix_kinds=("manual",))
def check_install_verify(ctx: Context) -> Outcome:
    problems: list[str] = []
    evidence: list[str] = []
    installed = ctx.read(ctx.install_dir / ".current_commit").strip()
    if not installed:
        evidence.append(f"commit file: {ctx.install_dir / '.current_commit'} (absent or empty)")
    else:
        evidence.append(f"commit: {installed[:12]}")

    version_file = ctx.install_dir / ".current_version"
    if installed:
        version = parse_version_file(ctx.read(version_file))
        if not version:
            problems.append(f"version is missing or unreadable in {version_file}")
        else:
            evidence.append(f"version: v{version.lstrip('v')}")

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
                data = json.loads(ctx.read(provenance))
            except ValueError:
                data = None
            source_revision = str(data.get("source_revision", "")) if isinstance(data, dict) else ""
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
            manual_fix(
                "Reinstall or update Caelestia",
                "caelestia install",
                ui="open_page",
                ui_target="updates",
            ),
        )
    return Outcome("ok", "Install matches its build", "Version, provenance and QML plugins agree.", evidence)


@doctor_check("install.liveness", fix_kinds=("explicit",))
def check_install_liveness(ctx: Context) -> Outcome:
    pid = ctx.shell_pid()
    if pid is not None:
        argv = ctx.cmdline_of(pid)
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
            manual_fix(
                "Update or rebuild Caelestia",
                "caelestia update",
                ui="open_page",
                ui_target="updates",
            ),
        )
    return Outcome("ok", "Every QML library resolves", f"Checked {plural(len(libraries), 'library')}.")


@doctor_check("install.config-path", fix_kinds=("manual",))
def check_install_config_path(ctx: Context) -> Outcome:
    package_config = Path("/etc/xdg/quickshell/caelestia/shell.qml")
    user_config = ctx.home / ".config/quickshell/caelestia/shell.qml"
    if not ctx.shell_config.is_file():
        return Outcome(
            "error",
            "Shell config is missing",
            f"{ctx.shell_config} does not exist.",
            [f"config: {ctx.shell_config}"],
            manual_fix(
                "Deploy the shell config",
                "caelestia install",
                ui="open_folder",
                ui_target=str(ctx.shell_config.parent),
            ),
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
                ui="open_folder",
                ui_target=str(user_config.parent),
            ),
        )
    return Outcome("ok", "Shell config is in place", f"Using {ctx.shell_config}.", [f"config: {ctx.shell_config}"])
