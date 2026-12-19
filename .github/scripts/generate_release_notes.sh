#!/usr/bin/env bash

set -euo pipefail

# Build release notes into the first argument (default: release_notes.md).
# Requires VERSION, GITHUB_REPOSITORY and GITHUB_SHA in the environment; GH_TOKEN
# must be set for gh api. LAST_TAG is optional (empty when there is no previous tag).
output="${1:-release_notes.md}"
: "${VERSION:?VERSION is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"
last_tag="${LAST_TAG:-}"

commit_notes="$(mktemp)"
trap 'rm -f "$commit_notes"' EXIT

new_contributors=""
if [[ -n "$last_tag" && "$last_tag" != "$VERSION" ]]; then
  git fetch origin dev:refs/remotes/origin/dev --force || true

  sync_commit="$(git rev-list "$last_tag..origin/dev" --ancestry-path --merges | tail -n 1 || true)"
  if [[ -n "$sync_commit" ]]; then
    git log "$sync_commit..origin/dev" --no-merges --invert-grep --grep='\[skip ci\]' --pretty='- %s (%h)' > "$commit_notes"
  else
    git log "$last_tag..$GITHUB_SHA" --no-merges --invert-grep --grep='\[skip ci\]' --pretty='- %s (%h)' > "$commit_notes"
  fi

  if generated_notes="$(
    gh api "repos/${GITHUB_REPOSITORY}/releases/generate-notes" \
      -f tag_name="$VERSION" \
      -f target_commitish="$GITHUB_SHA" \
      -f previous_tag_name="$last_tag" \
      --jq '.body' 2>/dev/null
  )"; then
    new_contributors="$(
      printf '%s\n' "$generated_notes" | awk '
          { gsub(/\r/, "") }
          /^## New Contributors$/ { in_section=1; next }
          in_section && (/^## / || /^\*\*Full Changelog\*\*:/) { exit }
          in_section && (/^- / || /^\* /) { sub(/^\* /, "- "); print }
        '
    )"
  else
    echo "warning: could not fetch new contributors from GitHub; continuing without them" >&2
  fi
else
  git log origin/main -n 15 --no-merges --invert-grep --grep='\[skip ci\]' --pretty='- %s (%h)' > "$commit_notes"
fi

emit_section() {
  local heading="$1" pattern="$2" sed_script="$3"
  if grep -qiE "$pattern" "$commit_notes"; then
    echo "#### $heading"
    grep -iE "$pattern" "$commit_notes" | sed -E "$sed_script"
    echo
  fi
}

{
  echo "### What's New in $VERSION"
  echo

  if [[ -s "$commit_notes" ]]; then
    emit_section "Major Changes" '^- (major)(\([^)]*\))?:' \
      's/^- (major)\(([^)]*)\): /- \2: /i; s/^- (major): /- /i'
    emit_section "Features" '^- (feat|feature)(\([^)]*\))?:' \
      's/^- (feat|feature)\(([^)]*)\): /- \2: /i; s/^- (feat|feature): /- /i'
    emit_section "Performance" '^- (perf|performance)(\([^)]*\))?:' \
      's/^- (perf|performance)\(([^)]*)\): /- \2: /i; s/^- (perf|performance): /- /i'
    emit_section "Bug Fixes" '^- (fix|bug)(\([^)]*\))?:' \
      's/^- (fix|bug)\(([^)]*)\): /- \2: /i; s/^- (fix|bug): /- /i'
  else
    echo "- Maintenance release for $VERSION."
    echo
  fi

  if [[ -n "$new_contributors" ]]; then
    echo "#### New Contributors"
    printf '%s\n' "$new_contributors"
    echo
  fi
} > "$output"
