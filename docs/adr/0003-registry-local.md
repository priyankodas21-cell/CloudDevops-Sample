# ADR 0003: Use a local container registry and deploy by digest

- **Status:** Accepted for local use. Replace when the project moves to GitHub or a cloud.
- **Date:** 2026-12-25

## Context

The cluster needs somewhere to pull images from, and what runs must be exactly what was tested and scanned. The repo is not on GitHub yet, and there is no cloud account.

## Decision

Run the open-source `registry:3` image as a container on `localhost:5001`, reachable only from the laptop and the kind network. `scripts/release.sh` scans, pushes and signs each image, then writes its **digest** to the config repo. Argo CD deploys that digest, never a tag.

## Alternatives considered

| Option | Why not |
|---|---|
| `kind load docker-image` | No registry to run, but it skips the push, sign and pull-by-digest steps this project wants to practise |
| Docker Hub | Needs an account and a network connection, and has pull limits |
| GitHub Container Registry (GHCR) | The planned next step. The GitHub Actions workflow already targets it |
| Artifact Registry | Needs a cloud account |

## Consequences

- Releases don't depend on an external registry, and a digest cannot be moved to point at a different image the way a tag can.
- The registry has no login and no TLS. That is acceptable only because it listens on `127.0.0.1`.
- Images exist only on this laptop. `scripts/down.sh --delete` removes them.
- Images are signed with a local key, because keyless signing needs an identity such as GitHub Actions'.
- The cluster does not check signatures when it starts a pod. The release script verifies them instead.

## Revisit when

The repo is pushed to GitHub (use GHCR) or the API runs on GCP (consider Artifact Registry, which uses the same IAM as the runtime). Deploying by digest stays the same either way.
