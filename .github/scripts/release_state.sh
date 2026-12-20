#!/usr/bin/env bash

set -euo pipefail

create_tag=false
case "${1:-}" in
  "") ;;
  --create-tag) create_tag=true ;;
  *)
    echo "usage: $0 [--create-tag]" >&2
    exit 2
    ;;
esac

: "${VERSION:?VERSION is required}"
: "${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
: "${GITHUB_SHA:?GITHUB_SHA is required}"

last_tag="$(git describe --tags --abbrev=0 --match 'v*' --exclude "$VERSION" 2>/dev/null || true)"

tag_exists=false
if tag_sha="$(gh api "repos/$GITHUB_REPOSITORY/git/ref/tags/$VERSION" --jq '.object.sha' 2>&1)" && [[ -n "$tag_sha" ]]; then
  if [[ "$tag_sha" != "$GITHUB_SHA" ]]; then
    echo "::error::tag $VERSION already points to $tag_sha, not $GITHUB_SHA; refusing to move it"
    exit 1
  fi
  tag_exists=true
  echo "Tag $VERSION already exists at $GITHUB_SHA."
elif [[ "$tag_sha" == *"HTTP 404"* ]]; then
  if [[ "$create_tag" == "true" ]]; then
    gh api "repos/$GITHUB_REPOSITORY/git/refs" \
      -f ref="refs/tags/$VERSION" -f sha="$GITHUB_SHA" >/dev/null
    tag_exists=true
    echo "Created tag $VERSION at $GITHUB_SHA."
  else
    echo "Tag $VERSION does not exist."
  fi
else
  echo "::error::could not query tag $VERSION: ${tag_sha:-empty response}"
  exit 1
fi

release_exists=false
if release_response="$(gh api "repos/$GITHUB_REPOSITORY/releases/tags/$VERSION" --jq '.tag_name' 2>&1)" && [[ -n "$release_response" ]]; then
  release_exists=true
  echo "Release $VERSION already exists."
elif [[ "$release_response" == *"HTTP 404"* ]]; then
  echo "Release $VERSION does not exist."
else
  echo "::error::could not query release $VERSION: ${release_response:-empty response}"
  exit 1
fi

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "last_tag=$last_tag"
    echo "tag_exists=$tag_exists"
    echo "exists=$release_exists"
  } >> "$GITHUB_OUTPUT"
fi
