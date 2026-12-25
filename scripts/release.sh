#!/usr/bin/env bash
# The CI/CD pipeline, on the laptop: check, build once, scan, push, SBOM, sign, verify, then
# commit the digest to the config repo. Argo CD does the deployment.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
mkdir -p dist

[ -z "$(git -C "$CONFIG_REPO" status --porcelain)" ] || { echo "Commit or discard changes in $CONFIG_REPO first"; exit 1; }

TAG=$(date -u +%Y%m%d-%H%M%S)
if git rev-parse -q --verify HEAD >/dev/null; then
  TAG=$TAG-$(git rev-parse --short HEAD)$([ -z "$(git status --porcelain)" ] || echo -dirty)
fi

step "Checks and build"
scripts/checks.sh & checks=$!
docker build -q --provenance=false -t "$IMAGE:$TAG" . >/dev/null || { wait "$checks" || true; echo "Build failed"; exit 1; }
wait "$checks"

step "Scan: fail on fixable HIGH/CRITICAL"
trivy image --quiet --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$IMAGE:$TAG"

step "Push"
docker push -q "$IMAGE:$TAG"
DIGEST=$(docker buildx imagetools inspect "$IMAGE:$TAG" --format '{{.Manifest.Digest}}')
REF=$IMAGE@$DIGEST
echo "$REF"

step "SBOM, signature, verification"
# GitHub Actions signs without a key, using its OIDC identity. A laptop has no such identity,
# so this uses a local key, and stays out of the public transparency log.
export COSIGN_PASSWORD=
if [ ! -f "$KEYS/cosign.key" ]; then
  mkdir -p "$KEYS" && chmod 700 "$KEYS"
  (cd "$KEYS" && cosign generate-key-pair)
fi
syft scan -q "registry:$REF" -o spdx-json=dist/sbom.spdx.json
SIGN=(--yes --key "$KEYS/cosign.key" --use-signing-config=false --tlog-upload=false)
cosign sign "${SIGN[@]}" "$REF"
cosign attest "${SIGN[@]}" --type spdxjson --predicate dist/sbom.spdx.json "$REF"
VERIFY=(--key "$KEYS/cosign.pub" --insecure-ignore-tlog=true)
cosign verify "${VERIFY[@]}" "$REF" >/dev/null
cosign verify-attestation "${VERIFY[@]}" --type spdxjson "$REF" >/dev/null
echo "signature and SBOM attestation verified"

step "Promote: commit the digest to the config repo"
sed -i -E "s|^( *digest: )sha256:[0-9a-f]{64}|\1$DIGEST|" "$CONFIG_REPO/apps/quickorder/kustomization.yaml"
if git -C "$CONFIG_REPO" diff --quiet; then
  echo "digest unchanged, nothing to promote"
else
  git -C "$CONFIG_REPO" commit -qam "Release quickorder $TAG"
fi
git -C "$CONFIG_REPO" push -q origin main
REV=$(git -C "$CONFIG_REPO" rev-parse HEAD)

step "Wait for Argo CD to roll it out"
k -n argocd annotate application quickorder argocd.argoproj.io/refresh=normal --overwrite >/dev/null
for _ in $(seq 100); do
  STATE=$(k -n argocd get application quickorder -o jsonpath='{.status.sync.revision} {.status.sync.status} {.status.health.status}')
  [ "$STATE" = "$REV Synced Healthy" ] && { echo "Synced and healthy: $TAG"; exit 0; }
  sleep 3
done
echo "Not healthy after 5 minutes: $STATE"; k -n quickorder get pods; exit 1
