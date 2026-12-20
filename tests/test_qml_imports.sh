#!/usr/bin/env bash
# Verify QML singletons have their required module imports.
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

test_colours_usage_imports_qs_services() {
    local missing
    missing="$(python3 - "$REPO_ROOT/shell" <<'PY'
import pathlib
import re
import sys

shell_dir = pathlib.Path(sys.argv[1])
missing = []

for path in sorted(shell_dir.rglob("*.qml")):
    rel = path.relative_to(shell_dir)
    if rel.parts[0] == "services":
        continue
    text = path.read_text(errors="ignore")
    no_comments = re.sub(r"//.*", "", text)
    no_comments = re.sub(r"/\*.*?\*/", "", no_comments, flags=re.S)
    if re.search(r"\bColours\.", no_comments):
        if not re.search(r"^\s*import\s+qs\.services\b", no_comments, re.M):
            missing.append(str(rel))

print("\n".join(missing))
PY
)"
    assert_eq "" "$missing" \
        "QML files using Colours must import qs.services (missing in: $missing)"
}

run_tests
