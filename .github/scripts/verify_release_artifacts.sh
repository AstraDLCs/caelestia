#!/usr/bin/env bash

set -euo pipefail

dist="${1:-dist}"

if [[ ! -d "$dist" ]]; then
  echo "::error::release artifact directory does not exist: $dist"
  exit 1
fi

cd "$dist"
shopt -s nullglob

checksums=(*.sha256)
if [[ "${#checksums[@]}" -eq 0 ]]; then
  echo "::error::no checksummed release artifacts were downloaded"
  exit 1
fi

shell_archives=(*.tar.gz)
if [[ "${#shell_archives[@]}" -eq 0 ]]; then
  echo "::error::no shell release archive was downloaded"
  exit 1
fi

installers=()
for candidate in caelestia-install-*; do
  if [[ "$candidate" == *.sha256 ]]; then
    continue
  fi
  installers+=("$candidate")
done
if [[ "${#installers[@]}" -eq 0 ]]; then
  echo "::error::no prebuilt installer was downloaded"
  exit 1
fi

artifacts=("${shell_archives[@]}" "${installers[@]}")
for artifact in "${artifacts[@]}"; do
  if [[ ! -f "${artifact}.sha256" ]]; then
    echo "::error::release artifact is missing its checksum: $artifact"
    exit 1
  fi
done

sha256sum -c ./*.sha256

echo "Verified release artifacts:"
printf '  %s\n' "${artifacts[@]}"
