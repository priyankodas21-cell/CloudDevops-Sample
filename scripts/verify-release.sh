#!/usr/bin/env bash
# Proves that a GHCR image was built by this repo's release workflow, on main, from one commit.
# Usage: scripts/verify-release.sh [commit] [image@digest]   (default: HEAD, and the image tagged with it)
set -euo pipefail
REPO=${GITHUB_REPOSITORY:-$(git remote get-url origin | sed -E 's#^.*github\.com[:/]##; s#\.git$##')}
COMMIT=$(git rev-parse "${1:-HEAD}")
IMAGE=ghcr.io/${REPO,,}
REF=${2:-$IMAGE@$(docker buildx imagetools inspect "$IMAGE:$COMMIT" --format '{{.Manifest.Digest}}')}
EXPECT=(
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
  --certificate-identity "https://github.com/$REPO/.github/workflows/release.yml@refs/heads/main"
  --certificate-github-workflow-sha "$COMMIT"
)
cosign verify "${EXPECT[@]}" "$REF" >/dev/null
cosign verify-attestation "${EXPECT[@]}" --type spdxjson "$REF" >/dev/null
printf '\nVerified, signature and SBOM:\n  image   %s\n  built by %s (release.yml on main)\n  commit  %s\n' "$REF" "$REPO" "$(git log -1 --format='%H %s' "$COMMIT")"
