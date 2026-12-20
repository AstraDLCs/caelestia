#!/usr/bin/env bash

set -euo pipefail

# Make the diff base predictable for the changed-file checks. Pull requests and
# merge queue runs carry an exact base SHA; it is fetched and exposed as
# CAELESTIA_DIFF_BASE (origin/ci-base) for the shared diff-base helper.
base_sha="${PR_BASE_SHA:-${MERGE_GROUP_BASE_SHA:-}}"
base_ref="${GITHUB_BASE_REF:-}"

if [[ -n "$base_sha" ]]; then
  if ! git cat-file -e "${base_sha}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth=1 origin "$base_sha"
  fi
  git update-ref refs/remotes/origin/ci-base "$base_sha"
  echo "CAELESTIA_DIFF_BASE=origin/ci-base" >> "$GITHUB_ENV"
elif [[ -n "$base_ref" ]]; then
  git fetch --no-tags --depth=1 origin "$base_ref"
else
  echo "No pull-request base; changed-file checks diff against the pushed commit."
fi
