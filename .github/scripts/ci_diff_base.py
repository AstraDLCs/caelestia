#!/usr/bin/env python3
"""Shared diff-base resolution for changed-file CI checks."""

from __future__ import annotations

import os


def base_spec() -> tuple[str, str] | None:
    """Return (target, separator) for a git diff against the change base.

    CAELESTIA_DIFF_BASE points at an exact ref prepared by
    prepare_diff_base.sh, so a two-dot diff is correct. A raw GITHUB_BASE_REF
    can be a moving branch, which needs the three-dot (merge-base) form.
    """
    exact = os.environ.get("CAELESTIA_DIFF_BASE")
    if exact:
        return exact, ".."
    base_ref = os.environ.get("GITHUB_BASE_REF")
    if base_ref:
        return f"origin/{base_ref}", "..."
    if os.environ.get("GITHUB_EVENT_NAME") == "push":
        return "HEAD^", ".."
    return None
