#!/usr/bin/env python3
"""Keep the blocked: dependency label in sync with explicit PR dependencies.

A line starting with ``Depends on:`` or ``Blocked by:`` and naming a ``#123``
pull request marks that PR as a dependency. While any referenced PR is open
the dependent PR gets the ``blocked: dependency`` label; once every referenced
PR has closed or merged the label is removed.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from pathlib import Path
from typing import Any, Protocol

LABEL = "blocked: dependency"

_DEPENDENCY_LINE_RE = re.compile(
    r"^[ \t]*(?:[-*][ \t]+)?(?:depends[ \t]+on|blocked[ \t]+by)[ \t]*:?[ \t]*(.+)$",
    re.IGNORECASE | re.MULTILINE,
)
_PR_NUMBER_RE = re.compile(r"(?<![\w/])#(\d+)\b")


class LabelClient(Protocol):
    def pull_state(self, number: int) -> str: ...

    def open_pulls(self) -> list[dict[str, Any]]: ...

    def labels(self, number: int) -> set[str]: ...

    def add_label(self, number: int) -> None: ...

    def remove_label(self, number: int) -> None: ...


def dependency_numbers(body: str, *, self_number: int | None = None) -> list[int]:
    """Return the pull request numbers named by Depends on/Blocked by lines."""
    numbers: list[int] = []
    for match in _DEPENDENCY_LINE_RE.finditer(body or ""):
        for ref in _PR_NUMBER_RE.finditer(match.group(1)):
            number = int(ref.group(1))
            if number == self_number or number in numbers:
                continue
            numbers.append(number)
    return numbers


def needs_block(states: dict[int, str]) -> bool:
    """A pull request stays blocked while any referenced PR is still open."""
    return any(state == "open" for state in states.values())


def sync_pull(client: LabelClient, number: int, body: str, labels: set[str]) -> None:
    dependencies = dependency_numbers(body, self_number=number)
    states = {dependency: client.pull_state(dependency) for dependency in dependencies}
    should_block = needs_block(states)
    has_label = LABEL in labels
    open_dependencies = [dependency for dependency, state in states.items() if state == "open"]

    if should_block and not has_label:
        client.add_label(number)
        names = ", ".join(f"#{dependency}" for dependency in open_dependencies)
        print(f"#{number}: added '{LABEL}' (open dependencies: {names})")
    elif not should_block and has_label:
        client.remove_label(number)
        print(f"#{number}: removed '{LABEL}' (no open dependencies)")
    else:
        print(f"#{number}: '{LABEL}' already in sync")


def refresh_dependents(client: LabelClient, dependency_number: int) -> None:
    """Re-evaluate every open PR that names the changed PR as a dependency."""
    for pull in client.open_pulls():
        number = int(pull.get("number") or 0)
        if not number or number == dependency_number:
            continue
        body = pull.get("body") or ""
        if dependency_number not in dependency_numbers(body, self_number=number):
            continue
        sync_pull(client, number, body, client.labels(number))


def decode_json_stream(text: str) -> list[dict[str, Any]]:
    """Decode the concatenated JSON documents produced by ``gh api --paginate``."""
    decoder = json.JSONDecoder()
    items: list[dict[str, Any]] = []
    index = 0
    length = len(text)
    while index < length:
        while index < length and text[index].isspace():
            index += 1
        if index >= length:
            break
        payload, index = decoder.raw_decode(text, index)
        if isinstance(payload, list):
            items.extend(item for item in payload if isinstance(item, dict))
        elif isinstance(payload, dict):
            items.append(payload)
    return items


class GitHub:
    def __init__(self, repo: str) -> None:
        self.repo = repo

    def _run(self, *args: str) -> subprocess.CompletedProcess[str]:
        result = subprocess.run(["gh", *args], capture_output=True, text=True)
        if result.returncode != 0:
            raise RuntimeError(f"gh {' '.join(args)} failed: {result.stderr.strip()}")
        return result

    def pull_state(self, number: int) -> str:
        result = subprocess.run(
            ["gh", "api", f"repos/{self.repo}/pulls/{number}"],
            capture_output=True,
            text=True,
        )
        if result.returncode != 0:
            stderr = result.stderr.lower()
            if "404" in stderr or "not found" in stderr:
                return "missing"
            raise RuntimeError(f"could not read pull request #{number}: {result.stderr.strip()}")
        try:
            payload = json.loads(result.stdout)
        except json.JSONDecodeError as exc:
            raise RuntimeError(f"could not parse pull request #{number}: {exc}") from exc
        return str(payload.get("state", "missing"))

    def open_pulls(self) -> list[dict[str, Any]]:
        result = self._run(
            "api",
            "--paginate",
            f"repos/{self.repo}/pulls?state=open&per_page=100",
        )
        return decode_json_stream(result.stdout)

    def labels(self, number: int) -> set[str]:
        result = self._run("pr", "view", str(number), "--repo", self.repo, "--json", "labels")
        payload = json.loads(result.stdout)
        return {
            str(label.get("name", ""))
            for label in payload.get("labels") or []
            if isinstance(label, dict)
        }

    def add_label(self, number: int) -> None:
        self._run("pr", "edit", str(number), "--repo", self.repo, "--add-label", LABEL)

    def remove_label(self, number: int) -> None:
        self._run("pr", "edit", str(number), "--repo", self.repo, "--remove-label", LABEL)


def _load_event(path: str) -> dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def _event_pull(event: dict[str, Any]) -> dict[str, Any]:
    pull = event.get("pull_request")
    if not isinstance(pull, dict) or "number" not in pull:
        raise SystemExit("event has no pull_request")
    return pull


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("sync", "refresh"))
    parser.add_argument("--event", required=True)
    parser.add_argument("--repo", required=True)
    args = parser.parse_args(argv)

    event = _load_event(args.event)
    pull = _event_pull(event)
    number = int(pull["number"])
    client = GitHub(args.repo)

    if args.mode == "sync":
        sync_pull(client, number, pull.get("body") or "", client.labels(number))
    else:
        refresh_dependents(client, number)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
