#!/usr/bin/env python3
from __future__ import annotations

import json
import os
import re
import sys

TITLE_RE = re.compile(
    r"^(major|feat|fix|perf|docs|refactor|test|build|ci|chore|style|revert)"
    r"(\([a-z0-9][a-z0-9-]*\))?: .+$"
)
ISSUE_REF_RE = re.compile(
    r"(?i)\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?|refs?)\s+"
    r"(?:https://github\.com/[^\s]+/issues/\d+|[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#\d+|#\d+)\b"
)
ISSUE_URL_RE = re.compile(r"https://github\.com/[^\s/]+/[^\s/]+/issues/\d+\b")
NO_ISSUE_RE = re.compile(r"(?im)^\s*[-*]\s*\[[xX]\]\s*No issue applies\b")
CHECKED_RE = re.compile(r"(?im)^\s*[-*]\s*\[[xX]\]\s+\S")

DEPENDABOT_AUTHORS = frozenset(
    {"app/dependabot", "dependabot[bot]", "dependabot-preview[bot]"}
)

PLACEHOLDERS = (
    "a sentence or two about what this pr does",
    "briefly describe what this pr changes",
    "describe the change and why it is needed",
    "describe how you verified the change",
    "describe how you tested these changes",
    "add screenshots if they are relevant",
    "add any other context here",
)


def section(body: str, header: str) -> str:
    pattern = r"#{1,3}[ \t]+" + re.escape(header) + r"[ \t]*\r?\n(.*?)(?=\r?\n#{1,3}[ \t]+|\Z)"
    match = re.search(pattern, body, re.DOTALL | re.IGNORECASE)
    return match.group(1).strip() if match else ""


def is_placeholder(text: str) -> bool:
    cleaned = re.sub(r"[#\-\*\s]", "", text)
    if len(cleaned) < 10:
        return True
    lowered = text.lower()
    for placeholder in PLACEHOLDERS:
        if placeholder in lowered and len(text.strip()) <= len(placeholder) + 15:
            return True
    return False


def validate_title(title: str) -> list[str]:
    if not TITLE_RE.match(title):
        return [
            "PR title must start with a conventional prefix such as "
            "`fix: ...`, `feat(scope): ...`, `perf: ...`, or `docs: ...`."
        ]
    return []


def validate_body(body: str) -> list[str]:
    errors: list[str] = []

    description = section(body, "What does this change?")
    if not description or is_placeholder(description):
        errors.append("The `What does this change?` section is missing or still contains placeholder text.")

    testing = section(body, "How did you test it?")
    if not testing or is_placeholder(testing):
        errors.append("The `How did you test it?` section is missing or still contains placeholder text.")

    issue_type = section(body, "Type")
    if not CHECKED_RE.search(issue_type):
        errors.append("Select at least one `Type` checkbox.")

    related = section(body, "Related issue")
    has_reference = bool(ISSUE_REF_RE.search(related) or ISSUE_URL_RE.search(related))
    if not has_reference:
        has_reference = bool(NO_ISSUE_RE.search(body))
    if not has_reference:
        errors.append(
            "Link the related issue in `Related issue` (for example `Refs #123`) "
            "or tick `No issue applies`."
        )

    return errors


def check_pr(title: str, body: str, base_ref: str, author: str = "") -> list[str]:
    if author in DEPENDABOT_AUTHORS:
        return validate_title(title)

    if base_ref == "main":
        if len(body.strip()) < 20:
            return ["PR description is empty - please add a sentence about what this changes"]
        return []

    errors = validate_title(title)
    errors.extend(validate_body(body))
    return errors


def main() -> int:
    event_path = os.environ.get("GITHUB_EVENT_PATH")
    if not event_path:
        print("Skipping PR metadata validation - not running in CI context.")
        return 0

    try:
        with open(event_path, encoding="utf-8") as handle:
            event = json.load(handle)
    except (json.JSONDecodeError, FileNotFoundError):
        print("Could not read GitHub event file")
        return 1

    pull_request = event.get("pull_request", {})
    title = pull_request.get("title", "") or ""
    body = pull_request.get("body", "") or ""
    base_ref = (pull_request.get("base") or {}).get("ref", "") or os.environ.get("BASE_REF", "")
    author = (pull_request.get("user") or {}).get("login", "") or ""

    errors = check_pr(title, body, base_ref, author)
    if errors:
        for error in errors:
            print(f"::error::{error}")
        return 1

    print("PR description looks good!")
    return 0


if __name__ == "__main__":
    sys.exit(main())
