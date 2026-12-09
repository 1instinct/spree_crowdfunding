#!/usr/bin/env bash
# Usage: version-check.sh check|release
#
# Release rule (see docs/ci-cd.md):
#   - Read VERSION from $VERSION_FILE; the tag is v<VERSION>.
#   - Tag does not exist: check mode reports it will be released; release mode
#     creates the tag at the current commit plus a GitHub Release with generated notes.
#   - Tag exists and nothing under RELEASE_PATHS changed since it: nothing to do.
#   - Tag exists and RELEASE_PATHS changed since it: fail, the version was not bumped.
set -euo pipefail

mode=${1:?usage: version-check.sh check|release}
VERSION_FILE=lib/spree_crowdfunding/version.rb
RELEASE_PATHS=(app config db lib '*.gemspec')

version=$(sed -nE "s/^[[:space:]]*VERSION = ['\"]([^'\"]+)['\"].*/\1/p" "$VERSION_FILE")
if ! [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error file=$VERSION_FILE::Could not read an X.Y.Z version (got '$version')"
  exit 1
fi
tag="v$version"

if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  if git diff --quiet "$tag" HEAD -- "${RELEASE_PATHS[@]}"; then
    echo "Tag $tag exists and no release-relevant files changed since it. Nothing to release."
    exit 0
  fi
  echo "::error file=$VERSION_FILE::Code under ${RELEASE_PATHS[*]} changed since $tag but the version is still $version. Bump $VERSION_FILE (see docs/ci-cd.md)."
  git diff --stat "$tag" HEAD -- "${RELEASE_PATHS[@]}"
  exit 1
fi

if [[ $mode == check ]]; then
  echo "Tag $tag does not exist yet; it will be created when this merges."
  exit 0
fi

echo "Creating $tag at $GITHUB_SHA"
gh release create "$tag" --target "$GITHUB_SHA" --title "$tag" --generate-notes
