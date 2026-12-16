#!/usr/bin/env python3
"""Aggregate job results into a single required gate check.

Path-filtered jobs may legitimately be skipped when the change classifier says
their area is not affected. Everything else that is skipped, failed, or
cancelled fails the gate.
"""

from __future__ import annotations

import argparse
import json
import os
import sys


def _result_of(entry: object) -> str:
    if isinstance(entry, dict):
        return str(entry.get("result", ""))
    return str(entry)


def _is_expected_area_skip(
    job: str, result: str, changes: dict[str, str], area_map: dict[str, str]
) -> bool:
    area = area_map.get(job)
    return bool(area) and result == "skipped" and str(changes.get(area, "")).lower() == "false"


def _is_expected_release_skip(job: str, result: str, event_name: str, base_ref: str) -> bool:
    if job != "release-update-safety" or result != "skipped":
        return False
    return not (event_name == "pull_request" and base_ref == "main")


def evaluate(
    needs: dict[str, object],
    changes: dict[str, str] | None,
    event_name: str,
    base_ref: str,
    area_map: dict[str, str] | None = None,
) -> tuple[list[str], list[str], bool]:
    changes = changes or {}
    area_map = area_map or {}
    failures: list[str] = []
    lines: list[str] = []

    for job in sorted(needs):
        result = _result_of(needs[job])
        if result == "success":
            lines.append(f"- [PASS] **{job}**")
        elif _is_expected_area_skip(job, result, changes, area_map):
            lines.append(f"- [SKIP] **{job}** - area not affected")
        elif _is_expected_release_skip(job, result, event_name, base_ref):
            lines.append(f"- [SKIP] **{job}** - not a main-targeted pull request")
        elif result == "skipped":
            lines.append(f"- [FAIL] **{job}** - expected job was skipped")
            failures.append(job)
        else:
            lines.append(f"- [FAIL] **{job}** - {result or 'unknown'}")
            failures.append(job)

    return failures, lines, not failures


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--title", default="Gate Results")
    args = parser.parse_args()

    needs = json.loads(os.environ.get("NEEDS_JSON", "{}") or "{}")
    changes = json.loads(os.environ.get("CHANGES_JSON", "{}") or "{}")
    area_map = json.loads(os.environ.get("AREA_MAP", "{}") or "{}")

    event_name = os.environ.get("EVENT_NAME") or os.environ.get("GITHUB_EVENT_NAME") or ""
    base_ref = os.environ.get("BASE_REF") or os.environ.get("GITHUB_BASE_REF") or ""

    failures, lines, ok = evaluate(needs, changes, event_name, base_ref, area_map)

    summary = [f"## {args.title}", ""]
    summary.extend(lines)
    if not ok:
        summary.extend(["", "Some checks failed. Please review the job logs above."])
    text = "\n".join(summary) + "\n"
    print(text, end="")

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")

    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
