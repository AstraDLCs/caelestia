#!/usr/bin/env python3
"""Classify changed files for path-filtered Validate jobs.

The classification is conservative: any CI/tooling change or an unavailable
diff runs every heavy job. For pull requests and merge groups the exact base ref
or SHA is used so a docs-only change can skip the Arch container builds.
"""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AREAS = ("shell", "cpp", "qml", "installer")


def _all_areas() -> dict[str, bool]:
    return {area: True for area in AREAS}


def changed_files() -> list[str] | None:
    """Return changed paths, or None when the full suite must run."""
    from ci_diff_base import base_spec

    event = os.environ.get("EVENT_NAME") or os.environ.get("GITHUB_EVENT_NAME") or ""
    if event not in ("pull_request", "merge_group"):
        return None

    spec = base_spec()
    if not spec:
        return None
    target, separator = spec
    result = subprocess.run(
        ["git", "diff", "--name-only", f"{target}{separator}HEAD"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        return None
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def classify(paths: list[str] | None) -> dict[str, bool]:
    if paths is None:
        return _all_areas()

    areas = {area: False for area in AREAS}
    for raw in paths:
        path = raw.strip().replace("\\", "/")
        if not path:
            continue
        path = path.removeprefix("./")

        if path.startswith(".github/") or path in ("Makefile", ".gitmodules", ".gitattributes"):
            return _all_areas()

        if path.startswith("installer/"):
            areas["installer"] = True
            continue

        if path.startswith("src/") or path.startswith("scripts/") or path.startswith("assets/"):
            areas["shell"] = True
            continue

        if path == ".qmllint.ini":
            areas["qml"] = True
            areas["shell"] = True
            continue

        if path.startswith("shell/"):
            areas["shell"] = True
            if path.endswith(".qml"):
                areas["qml"] = True
            if (
                path.startswith(("shell/plugin/", "shell/extras/"))
                or path.endswith((".cpp", ".cc", ".hpp", ".h"))
                or path in ("shell/CMakeLists.txt", "shell/CMakePresets.json")
                or path.startswith("shell/.clang")
            ):
                areas["cpp"] = True

    return areas


def main() -> int:
    paths = changed_files()
    areas = classify(paths)
    if paths is None:
        print("Running full validation (diff unavailable or non-PR event).")
    else:
        enabled = ", ".join(area for area in AREAS if areas[area]) or "none"
        print(f"Changed files: {len(paths)}; heavy areas: {enabled}")

    output = os.environ.get("GITHUB_OUTPUT")
    lines = [f"{area}={'true' if areas[area] else 'false'}" for area in AREAS]
    if output:
        with open(output, "a", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")
    else:
        print("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
