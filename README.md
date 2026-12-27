# QuickOrder

A small orders API with the delivery platform around it, running entirely on one laptop.

```
scripts/release.sh ──> registry ──> config repo ──> Argo CD ──> kind: orders API ──> Postgres
(test, build, scan,   localhost     (new image      (pulls      (probes, HPA, PDB,   (StatefulSet,
 SBOM, sign)          :5001          digest)         from Git)   NetworkPolicy)       1 replica)

Prometheus + Grafana watch the API (99.9% SLO, burn-rate alerts). Terraform installs the platform.
```

## Everyday use

Run these inside WSL, from `~/code/quickorder`. Docker Desktop must be running.

| Command | What it does |
|---|---|
| `scripts/up.sh` | Creates the platform, or resumes it after a reboot |
| `scripts/release.sh` | Tests, builds, scans, signs and deploys the current code |
| `scripts/checks.sh` | Runs only the gates, deploys nothing |
| `scripts/smoke.sh` | Checks every piece of the running platform |
| `scripts/urls.sh` | Prints URLs and logins |
| `scripts/down.sh` | Stops everything, keeps the data |
| `scripts/down.sh --delete` | Deletes the cluster, **including its orders**, and the registry |

| | URL |
|---|---|
| Orders API | http://localhost:8080 |
| Argo CD | http://localhost:8081 |
| Grafana | http://localhost:3001 (dashboard "QuickOrder SLO") |
| Prometheus | http://localhost:9090 |

Roll back: in `~/code/quickorder-config`, `git revert <release commit> && git push`.

## Events

Saving an order also saves an `order.created` event in the `outbox` table. `src/worker.js` publishes
those events to Pub/Sub, receives them, and handles each one once, even if Pub/Sub delivers it twice.
This runs in Compose only (with Google's emulator); the kind cluster has no worker yet.

```
docker compose up -d --build --wait        # API, Postgres, Pub/Sub emulator, worker
npm run pubsub:up && npm run test:pubsub   # test the worker against the emulator
```

## Where things are

| Path | Contents |
|---|---|
| `src/`, `test/`, `migrations/` | The API |
| `docs/` | Architecture decisions (`adr/`) and the draft SLOs (`slo.md`) |
| `infra/local/` | kind config and Terraform (Docker, Kubernetes and Helm providers) |
| `infra/docker/` | A small separate Terraform stack: network, Postgres module and the API from GHCR (see `DAY6.md`) |
| `infra/gcp/` | The GCP design in Terraform. Checked in CI, **not deployed** (see `DAY7.md`) |
| `k8s/` | Kubernetes basics on a separate practice cluster (see `DAY8.md`) |
| `policy/` | Rules (conftest): `workloads.rego` for the manifests, `terraform.rego` for `infra/gcp` |
| `.github/workflows/ci.yaml` | The PR gates on GitHub Actions |
| `.github/workflows/infra.yml` | Checks `infra/gcp` without a cloud account |
| `.github/workflows/release.yml` | The release on merge to `main`: build, scan, push, SBOM, keyless sign, verify |
| `~/code/quickorder-config` | Separate repo: what should be running in the cluster |

## Local stand-ins the cluster still uses

| Now | Later |
|---|---|
| `scripts/release.sh` | GitHub Actions |
| Registry container on `localhost:5001` | GitHub Container Registry |
| Bare repo `~/code/quickorder-config.git`, served read-only by a container | A GitHub repo |
| cosign with a key in `~/.config/quickorder` | Keyless cosign, using the workflow's identity |

To switch: push both repos, then change `repoURL` in `infra/local/values/application.yaml` and
`newName`/`digest` in the config repo's `kustomization.yaml`.
