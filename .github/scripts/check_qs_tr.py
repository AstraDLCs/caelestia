#!/usr/bin/env python3
"""Check the source strings handed to qsTr for translation bugs lupdate cannot catch.

Only the files a change touches are checked, like check_cpp_format.py: the tree
has a backlog of older strings, and flagging all of them on every pull request
would bury the one the change introduced.

Errors: a string that cannot be translated correctly.
  - an empty source string, which is reserved for the catalogue header
  - placeholders that do not start at %1 or skip a number, so .arg() cannot
    line them up with the arguments it is given
  - a TRANSLATORS comment that is not immediately above the qsTr() call it
    describes, which lupdate drops

Usage:
    python3 .github/scripts/check_qs_tr.py            # changed files vs the base branch
    python3 .github/scripts/check_qs_tr.py FILE...    # explicit files
    python3 .github/scripts/check_qs_tr.py --all      # every QML file in the tree
"""

import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
QML_SUFFIX = ".qml"

QS_TR = re.compile(r'qsTr\(\s*"((?:[^"\\]|\\.)*)"')
PLACEHOLDER = re.compile(r"%(\d+)")
TRANSLATORS = re.compile(r"^\s*//\s*TRANSLATORS:")

RED = "\033[0;31m"
GREEN = "\033[0;32m"
BOLD = "\033[1m"
RESET = "\033[0m"


def changed_files() -> list[str]:
    from ci_diff_base import base_spec

    spec = base_spec()
    if not spec:
        print("Not a pull request or push - pass files or --all")
        return []
    target, separator = spec
    result = subprocess.run(
        ["git", "diff", "--name-only", f"{target}{separator}HEAD"],
        capture_output=True,
        text=True,
        cwd=ROOT,
    )
    if result.returncode != 0:
        print(f"Could not diff against {target}: {result.stderr.strip()}")
        return []
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def tracked_qml() -> list[str]:
    result = subprocess.run(["git", "ls-files"], capture_output=True, text=True, cwd=ROOT)
    return [line.strip() for line in result.stdout.splitlines() if line.strip().endswith(QML_SUFFIX)]


def check_file(rel: str) -> list[str]:
    path = ROOT / rel
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    problems: list[str] = []

    for index, line in enumerate(lines):
        if TRANSLATORS.match(line):
            following = next((candidate for candidate in lines[index + 1 :] if candidate.strip()), "")
            if not QS_TR.search(following):
                problems.append(f"{rel}:{index + 1}: TRANSLATORS comment is not immediately above a qsTr() call")

        for match in QS_TR.finditer(line):
            source = match.group(1)
            if source == "":
                problems.append(f"{rel}:{index + 1}: qsTr() has an empty source string")
                continue

            numbers = sorted({int(number) for number in PLACEHOLDER.findall(source)})
            if numbers and numbers != list(range(1, len(numbers) + 1)):
                found = ", ".join(f"%{number}" for number in numbers)
                problems.append(f"{rel}:{index + 1}: placeholders must run from %1 without gaps, found {found}")

    return problems


def main() -> int:
    args = sys.argv[1:]
    if "--all" in args:
        files = tracked_qml()
    elif args:
        files = [name for name in args if Path(name).exists()]
    else:
        files = [name for name in changed_files() if name.endswith(QML_SUFFIX)]

    files = [name for name in files if (ROOT / name).exists()]
    if not files:
        print("No QML files to check")
        return 0

    problems: list[str] = []
    for rel in files:
        problems.extend(check_file(rel))

    if problems:
        print(f"{BOLD}{RED}{len(problems)} translation string problem(s):{RESET}")
        for problem in problems:
            print(f"  {problem}")
        return 1

    print(f"{GREEN}Checked {len(files)} file(s); no translation string problems.{RESET}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
