"""KDE/KWin integration checks."""

from __future__ import annotations

import re
from pathlib import Path

from ..context import Context
from ..model import Outcome, doctor_check, explicit_fix, manual_fix


def _kwin_plugin_dirs(ctx: Context) -> list[Path]:
    directories: list[Path] = []
    qtpaths = ctx.which("qtpaths6")
    if qtpaths is not None:
        result = ctx.run([qtpaths, "--query", "QT_INSTALL_PLUGINS"], timeout=2.0)
        if result.returncode == 0 and result.stdout.strip():
            directories.append(Path(result.stdout.strip()) / "kwin/effects/plugins")
    for path in (
        "/usr/lib/qt6/plugins",
        "/usr/lib64/qt6/plugins",
        "/usr/local/lib/qt6/plugins",
        "/usr/local/lib64/qt6/plugins",
        "/usr/lib/x86_64-linux-gnu/qt6/plugins",
        "/usr/lib/aarch64-linux-gnu/qt6/plugins",
        "/usr/lib/arm-linux-gnueabihf/qt6/plugins",
    ):
        candidate = Path(path) / "kwin/effects/plugins"
        if candidate not in directories:
            directories.append(candidate)
    return directories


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
    if enabled.returncode != 0:
        return Outcome("skipped", "KWin configuration could not be read", enabled.stderr.strip())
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
    for directory in _kwin_plugin_dirs(ctx):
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
        manual_fix(
            "Update or rebuild Caelestia",
            "caelestia update",
            ui="open_page",
            ui_target="updates",
        ),
        docs="docs/TROUBLESHOOTING.md#38-workspace-tracker-effect-stops-loading-after-a-kde-update",
    )


@doctor_check("kde.rounded-corners", fix_kinds=("manual",))
def check_kde_rounded_corners(ctx: Context) -> Outcome:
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
            "kwin4_effect_shapecornersEnabled",
        ]
    )
    if enabled.returncode != 0:
        return Outcome("skipped", "KWin configuration could not be read", enabled.stderr.strip())
    if enabled.stdout.strip() != "true":
        return Outcome("ok", "Rounded corners effect is not enabled")
    loaded = ctx.run(
        [
            "qdbus6",
            "org.kde.KWin",
            "/Effects",
            "org.kde.kwin.Effects.isEffectLoaded",
            "kwin4_effect_shapecorners",
        ],
        timeout=2.0,
    )
    if loaded.returncode == 0 and loaded.stdout.strip() == "true":
        return Outcome("ok", "Rounded corners effect is loaded")
    detail = "not loaded by KWin"
    evidence = ["effect is enabled in kwinrc"]
    plugin = None
    for directory in _kwin_plugin_dirs(ctx):
        candidate = directory / "kwin4_effect_shapecorners.so"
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
        "Rounded corners effect is not loaded",
        detail,
        evidence,
        manual_fix(
            "Update or rebuild Caelestia",
            "caelestia update",
            ui="open_page",
            ui_target="updates",
        ),
        docs="docs/TROUBLESHOOTING.md#326-rounded-window-corners-stop-after-a-kde-update",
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
    candidates: list[Path] = []
    for base in (ctx.data_home, ctx.home / ".local/share"):
        candidate = base / "applications/quickshell.desktop"
        if candidate not in candidates:
            candidates.append(candidate)
    desktop_file = next((path for path in candidates if path.is_file()), None)
    required = ("zkde_screencast_unstable_v1", "org_kde_plasma_window_management")
    if desktop_file is None:
        return Outcome(
            "warning",
            "Quickshell's Wayland interface declaration is missing",
            "Window previews and screencasting need the desktop entry that requests them.",
            [f"missing: {candidates[0]}"],
            manual_fix(
                "Recreate the desktop entry",
                "caelestia install",
                ui="open_page",
                ui_target="updates",
            ),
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
            manual_fix(
                "Recreate the desktop entry",
                "caelestia install",
                ui="open_page",
                ui_target="updates",
            ),
            docs="docs/TROUBLESHOOTING.md#33-window-thumbnails--screencast-not-working",
        )
    return Outcome("ok", "Quickshell's Wayland interface declaration is in place", evidence=[f"file: {desktop_file}"])


@doctor_check("kde.lock-screen", fix_kinds=("manual",))
def check_kde_lock_screen(ctx: Context) -> Outcome:
    candidates: list[Path] = []
    for base in (ctx.data_home, ctx.home / ".local/share", Path("/usr/share")):
        candidate = base / "plasma/shells/caelestia.desktop/contents/lockscreen/LockScreen.qml"
        if candidate not in candidates:
            candidates.append(candidate)
    installed = [path for path in candidates if path.is_file()]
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
