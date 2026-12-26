#!/usr/bin/env bash
# Prints a release as JSON, with the times needed to compute DORA lead time later.
# Usage: release-record.sh <commit> <image@digest> [previous main commit]
set -euo pipefail
COMMIT=$1 REF=$2 BEFORE=${3:-}
RANGE=$COMMIT^!
# Everything this release added to main. Not possible on the first push or after a rewrite.
if [ -n "$BEFORE" ] && git merge-base --is-ancestor "$BEFORE" "$COMMIT" 2>/dev/null && [ "$BEFORE" != "$COMMIT" ]; then
  RANGE=$BEFORE..$COMMIT
fi
FIRST=$(git log --format=%at "$RANGE" | sort -n | sed -n 1p)
jq -n --arg commit "$COMMIT" --arg image "$REF" --argjson first "$FIRST" \
  --argjson committed "$(git log -1 --format=%ct "$COMMIT")" --argjson now "$(date +%s)" '{
    commit: $commit,
    image: $image,
    firstCommitAt: ($first | todate),
    commitAt: ($committed | todate),
    releasedAt: ($now | todate),
    leadTimeSeconds: ($now - $first)
  }'
