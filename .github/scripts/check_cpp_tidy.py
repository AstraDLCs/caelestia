#!/usr/bin/env python3
"""Run clang-tidy over the C++ sources a change touches.

The plugin predates the tidy config in shell/.clang-tidy, so linting the whole
tree would fail on a backlog that has nothing to do with the change. A file that
is touched still carries that backlog, so a pull request is only held to the
lines it adds: the diff's changed line ranges are passed to clang-tidy as
--line-filter, which suppresses findings anywhere else in the file. Passing
files explicitly or --all lints those files in full.

Headers are skipped on purpose. clang-tidy resolves a header through a
translation unit, and picking one for an arbitrary header would lint code the
change never touched. Header-only edits are still covered by the build.

The compilation database comes from a configured build directory. Precompiled
headers are disabled there: the database then names the sources alone, and
clang-tidy does not try to read a PCH the configure step never built.

    cmake --preset tidy    # run from shell/

Usage:
    python3 .github/scripts/check_cpp_tidy.py --build-dir build-tidy
    python3 .github/scripts/check_cpp_tidy.py --build-dir build-tidy FILE...
    python3 .github/scripts/check_cpp_tidy.py --build-dir build-tidy --all
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PATH_CWD = Path.cwd()
CPP_TREES = ("shell/plugin",)
CPP_SUFFIXES = (".cpp", ".cc")

RED = "\033[0;31m"
GREEN = "\033[0;32m"
YELLOW = "\033[0;33m"
BOLD = "\033[1m"
RESET = "\033[0m"


def clang_tidy() -> str | None:
    return shutil.which("clang-tidy")


def diff_args() -> list[str] | None:
    """How to diff the change under review, or None when there is nothing to diff.

    Three dots for a pull request so the base branch's own progress is not
    counted as this change's lines.
    """
    base_ref = os.environ.get("GITHUB_BASE_REF")
    if base_ref:
        return [f"origin/{base_ref}...HEAD"]
    if os.environ.get("GITHUB_EVENT_NAME") == "push":
        return ["HEAD^..HEAD"]
    return None


def changed_files() -> list[str]:
    spec = diff_args()
    if not spec:
        print("Not a pull request or push - pass files or --all")
        return []
    result = subprocess.run(
        ["git", "diff", "--name-only", *spec],
        capture_output=True,
        text=True,
        cwd=ROOT,
    )
    if result.returncode != 0:
        print(f"Could not diff {' '.join(spec)}: {result.stderr.strip()}")
        return []
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def changed_lines(rel: str) -> list[list[int]]:
    """Line ranges the change adds or rewrites in one file, for --line-filter."""
    spec = diff_args()
    if not spec:
        return []
    result = subprocess.run(
        ["git", "diff", "--unified=0", *spec, "--", rel],
        capture_output=True,
        text=True,
        cwd=ROOT,
    )
    if result.returncode != 0:
        return []
    ranges: list[list[int]] = []
    for line in result.stdout.splitlines():
        if not line.startswith("@@"):
            continue
        added = line.split("+", 1)[1].split(" ", 1)[0]
        start_text, _, count_text = added.partition(",")
        start = int(start_text)
        count = int(count_text or "1")
        if count > 0:
            ranges.append([start, start + count - 1])
    return ranges


def tracked_sources() -> list[str]:
    result = subprocess.run(["git", "ls-files"], capture_output=True, text=True, cwd=ROOT)
    files = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return [name for name in files if is_source(name)]


def is_source(rel: str) -> bool:
    return rel.endswith(CPP_SUFFIXES) and rel.startswith(CPP_TREES)


def compilation_database(build_dir: Path) -> set[str]:
    """Every source path the build knows about, resolved.

    A path is stored twice when relative: resolved against the current directory
    and against the build directory, so a database written from another checkout
    root still matches here.
    """
    path = build_dir / "compile_commands.json"
    if not path.is_file():
        return set()
    entries = json.loads(path.read_text(encoding="utf-8"))
    known: set[str] = set()
    for entry in entries:
        raw = entry["file"]
        if os.path.isabs(raw):
            known.add(str(Path(raw).resolve()))
        else:
            known.add(str((PATH_CWD / raw).resolve()))
            known.add(str((build_dir / raw).resolve()))
    return known


def has_entry(known: set[str], absolute: Path, rel: str) -> bool:
    if str(absolute) in known:
        return True
    suffix = "/" + rel.replace("\\", "/")
    return any(candidate.replace("\\", "/").endswith(suffix) for candidate in known)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-dir", default=os.environ.get("TIDY_BUILD_DIR", "build-tidy"))
    parser.add_argument("--all", action="store_true", help="lint every plugin source")
    parser.add_argument("files", nargs="*")
    args = parser.parse_args()

    exe = clang_tidy()
    if not exe:
        print("clang-tidy is not installed")
        return 1

    build_dir = (ROOT / args.build_dir).resolve()
    database = compilation_database(build_dir)
    if not database:
        print(f"No compilation database in {build_dir}")
        print("Configure with -DCMAKE_EXPORT_COMPILE_COMMANDS=ON first")
        return 1

    if args.all:
        files = tracked_sources()
        line_filter = False
    elif args.files:
        files = [name for name in args.files if is_source(name)]
        line_filter = False
    else:
        files = [name for name in changed_files() if is_source(name)]
        line_filter = True

    files = [name for name in files if (ROOT / name).exists()]
    if not files:
        print("No C++ sources to lint")
        return 0

    # Qt generates the Services Wayland headers at build time. Configuring
    # the compilation database alone leaves clang-tidy unable to parse them.
    if any(name.startswith("shell/plugin/src/Caelestia/Services/") for name in files):
        result = subprocess.run(["cmake", "--build", str(build_dir), "--target", "caelestia-services_autogen"])
        if result.returncode:
            return result.returncode

    print(f"Linting {len(files)} file(s) with {exe}")
    failed: list[str] = []
    checked = 0
    for rel in files:
        absolute = (ROOT / rel).resolve()
        if not has_entry(database, absolute, rel):
            print(f"{YELLOW}skipping {rel}: no compile command{RESET}")
            continue

        checked += 1
        command = [exe, "-p", str(build_dir), "--quiet", "--warnings-as-errors=*"]
        if line_filter:
            ranges = changed_lines(rel)
            if not ranges:
                print(f"skipping {rel}: the change adds no lines to it")
                continue
            command += ["--line-filter", json.dumps([{"name": str(absolute), "lines": ranges}])]
        result = subprocess.run(
            command + [str(absolute)],
            capture_output=True,
            text=True,
            cwd=ROOT,
        )
        if result.returncode != 0:
            failed.append(rel)
            print(f"\n{BOLD}{RED}{rel}{RESET}")
            print((result.stdout or "") + (result.stderr or ""))

    if files and checked == 0:
        print(f"{BOLD}{RED}None of the {len(files)} changed file(s) are in the compilation database{RESET}")
        return 1

    if failed:
        print(f"\n{BOLD}{RED}{len(failed)} of {len(files)} file(s) have clang-tidy findings{RESET}")
        return 1

    print(f"{GREEN}No clang-tidy findings in the checked file(s).{RESET}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
