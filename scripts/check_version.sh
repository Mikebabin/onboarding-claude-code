#!/bin/sh
# Fails when the product changed since BASE and the version did not.
#
#   scripts/check_version.sh [BASE]            (default: origin/main)
#
# An example of turning a prose rule ("raise the version in every change users can see") into
# a check that goes red. Set these for your project, here or in the environment:
#   VERSION_FILE     the file holding the version           (default: package.json)
#   VERSION_PATTERN  a grep -E pattern for its version line (default: "version")
#   WATCH            the paths that count as the product    (default: src)
# A change that truly alters nothing a user sees can say so with "[no-version]" in a commit
# message. Makes no network requests.
set -eu
base="${1:-origin/main}"
file="${VERSION_FILE:-package.json}"
pattern="${VERSION_PATTERN:-\"version\"}"
watch="${WATCH:-src}"

git rev-parse --verify --quiet "$base^{commit}" >/dev/null || { echo "version check: no such commit: $base"; exit 2; }
# shellcheck disable=SC2086  # WATCH is a list of paths on purpose
changed="$(git diff --name-only "$base"...HEAD -- $watch)"
[ -n "$changed" ] || { echo "version check: nothing under '$watch' changed"; exit 0; }
if git diff "$base"...HEAD -- "$file" | grep -E '^\+' | grep -v '^+++' | grep -Eq -- "$pattern"; then
  echo "version check: ok"; exit 0
fi
if git log --format=%B "$base"..HEAD | grep -qF '[no-version]'; then
  echo "version check: skipped by [no-version]"; exit 0
fi
echo "version check: FAILED. These changed without a version change in $file:"
echo "$changed" | sed 's/^/  /'
exit 1
