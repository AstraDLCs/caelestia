#!/usr/bin/env bash

set -euo pipefail

dist="${1:-dist}"
notes="${2:-release_notes.md}"

: "${VERSION:?VERSION is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"
: "${GITHUB_STEP_SUMMARY:?GITHUB_STEP_SUMMARY is required}"
tag_exists="${TAG_EXISTS:-false}"
release_exists="${RELEASE_EXISTS:-false}"

shopt -s nullglob
assets=("$dist"/*.tar.gz "$dist"/*.tar.gz.sha256 "$dist"/caelestia-install-*)
if [[ "${#assets[@]}" -eq 0 ]]; then
  echo "::error::no release assets were found in $dist"
  exit 1
fi

{
  echo "## Release dry run — ${VERSION}"
  echo
  echo "No tag, release, or sync PR was created."
  echo
  echo "- Commit: \`${GITHUB_SHA}\`"
  echo "- Previous tag: \`${LAST_TAG:-<none>}\`"
  if [[ "$tag_exists" == "true" ]]; then
    echo "- Tag \`${VERSION}\`: already exists at this commit; publish would reuse it."
  else
    echo "- Tag \`${VERSION}\`: would be created at this commit."
  fi
  if [[ "$release_exists" == "true" ]]; then
    echo "- Release \`${VERSION}\`: already exists; publish would refuse to modify it."
  else
    echo "- Release \`${VERSION}\`: would be created."
  fi
  echo
  echo "### Artifacts"
  echo
  echo '```'
  printf '%s\n' "${assets[@]}"
  echo '```'
  echo
  echo "### Release notes preview"
  echo
  cat "$notes"
} >> "$GITHUB_STEP_SUMMARY"

echo "Dry run summary written to the job summary."
cat "$notes"
