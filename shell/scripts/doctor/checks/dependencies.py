"""Installed tool and font checks."""

from __future__ import annotations

from ..context import Context, norm_text
from ..model import Outcome, doctor_check, manual_fix, plural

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
    ("Material Symbols Rounded", "materialsymbolsrounded", "icons", "ttf-material-symbols-variable"),
    ("JetBrainsMono Nerd Font", "jetbrainsmononerd", "terminal and code glyphs", "ttf-jetbrains-mono-nerd"),
    ("Noto Color Emoji", "notocoloremoji", "colour emoji", "noto-fonts-emoji"),
)


@doctor_check("deps.fonts", fix_kinds=("manual",))
def check_deps_fonts(ctx: Context) -> Outcome:
    if ctx.which("fc-match") is None:
        return Outcome("skipped", "fontconfig is not available", "The installed fonts cannot be checked.")
    missing: list[str] = []
    missing_packages: list[str] = []
    evidence: list[str] = []
    for family, expected, feature, package in FONT_REQUIREMENTS:
        result = ctx.run(["fc-match", "-f", "%{family}", family])
        actual = result.stdout.strip()
        if expected in norm_text(actual):
            evidence.append(f"{family}: {actual or 'present'}")
            continue
        missing.append(family)
        missing_packages.append(package)
        evidence.append(f"{family}: got {actual or 'nothing'} ({feature})")
    if not missing:
        return Outcome("ok", "The required fonts are installed", evidence=evidence)
    command = ""
    if ctx.distro_family() == "arch":
        command = "sudo pacman -S --needed " + " ".join(missing_packages)
    return Outcome(
        "warning",
        plural(len(missing), "font") + " missing",
        "Missing: " + ", ".join(missing) + ". Icons or text may fall back to another font.",
        evidence,
        manual_fix("Install the missing fonts", command) if command else None,
    )
