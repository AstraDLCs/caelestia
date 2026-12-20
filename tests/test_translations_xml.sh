#!/usr/bin/env bash
# suite: fast

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TS_DIR="$REPO_ROOT/shell/translations"
CROWDIN_WF="$REPO_ROOT/.github/workflows/crowdin.yml"

test_ts_sources_use_lupdate_quote_escaping() {
    local out
    out=$(
        python3 - "$TS_DIR" <<'PY'
import glob
import os
import re
import sys
import xml.etree.ElementTree as ET

ts_dir = sys.argv[1]
errors = []

for path in sorted(glob.glob(os.path.join(ts_dir, "caelestia_*.ts"))):
    try:
        ET.parse(path)
    except ET.ParseError as exc:
        errors.append(f"{os.path.basename(path)}: invalid XML ({exc})")
        continue

    with open(path, encoding="utf-8") as fh:
        content = fh.read()

    bad = [
        m.group(1)
        for m in re.finditer(r"<source>(.*?)</source>", content, re.DOTALL)
        if "'" in m.group(1) or '"' in m.group(1)
    ]
    if bad:
        sample = bad[0].splitlines()[0][:60]
        errors.append(
            f"{os.path.basename(path)}: {len(bad)} <source> entries with unescaped quotes (e.g. {sample!r})"
        )

if errors:
    print("\n".join(errors))
    sys.exit(1)
PY
    )
    assert_eq "0" "$?" "all .ts files must be valid XML with &apos;/&quot; in <source>: $out"
}

test_crowdin_workflow_normalizes_catalogs_before_sync() {
    assert_file_contains "$CROWDIN_WF" 'tools/update-translations.sh' \
        "crowdin workflow must normalize catalogs with lupdate before syncing"
}

run_tests
