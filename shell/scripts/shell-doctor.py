#!/usr/bin/env python3
"""Diagnose the Caelestia shell and fix the problems the shell owns.

The startup ladder in shell-health.sh records what happened; this is what looks at
the machine now. The checks, result model, fix allowlist and CLI live in the
doctor package beside this file.

Nothing is sent anywhere and nothing changes during a scan. Fixes are an explicit
allowlist of shell-owned actions: restart the shell, write or clear its flags,
toggle a plugin, reload a service. Everything else is printed as a command for the
person to run.

Exit codes: 0 no errors (warnings allowed unless --strict), 1 errors remain (or a
requested fix did not resolve), 2 usage or engine failure.

The output contract is schema 1: one JSON document on stdout with --json, and all
diagnostics on stderr. Human output is grouped by category.

    shell-doctor.py [CHECKS...] [--category CAT] [--json] [--verbose] [--list]
                    [--fix ID...] [--auto-fix] [--dry-run] [--strict]
                    [--live PATH]
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from doctor.cli import main


if __name__ == "__main__":
    sys.exit(main())
