# Day 7 — Terraform for GCP (reviewed, not deployed)

**Done when:** a PR that adds `roles/editor` fails the policy check.

There is no cloud account yet, so `infra/gcp/` has never been applied. The checks prove that the code is valid and follows the rules. They **don't** prove that GCP would accept it.

## What it describes

| Module | What it creates |
|---|---|
| `cloud_run` | The API, running as its own service account. Private until someone grants `roles/run.invoker` |
| `artifact_registry` | Docker images, with tags that can't be moved |
| `pubsub` | The `orders` topic, the worker's subscription, and a dead-letter topic for events that fail 5 times |
| `secret` | The `DATABASE_URL` secret, without its value |
| `github_oidc` | Lets GitHub Actions log in without a key, only from this repo and only from `main` |

## Learn

- **Workload Identity Federation:** GitHub gives the job a short-lived token, and GCP swaps it for temporary access. There is no key to leak. Every repo on GitHub gets tokens from the same issuer, so the `attribute_condition` is the real lock.
- **Dead-letter topic:** a message that keeps failing is moved aside, so it isn't retried forever.
- **Policy as code:** a rule that a machine checks on every PR, not one that a reviewer has to remember.

## The checks (`.github/workflows/infra.yml`, no login needed)

| Check | Finds |
|---|---|
| Conftest | Our own rules: `roles/owner` or `roles/editor`, `0.0.0.0/0`, missing labels |
| `terraform validate` | Wrong or missing arguments |
| TFLint | Unused or undeclared things |
| Checkov | Known security mistakes. Four exceptions are written next to the code, each with a reason |

Conftest reads the code, not a plan, so it can't see a role passed in from outside with `-var`.

Run them locally with `scripts/checks.sh`.

## Prove it (screenshot)

```bash
git switch -c demo/editor-role main
cat >> infra/gcp/main.tf <<'T'

resource "google_project_iam_member" "demo" {
  project = var.project_id
  role    = "roles/editor"
  member  = google_service_account.api.member
}
T
git commit -am "Demo: give the API the editor role" && git push -u origin HEAD
```

Open a PR. The `gcp` check fails with `roles/editor gives access to almost everything`. Close the PR without merging. To make it block, add `gcp` to the required checks in the ruleset (see `DAY4.md`).

## Later, with a cloud account

1. Do the Google Skills Terraform-on-GCP lab, to see a real apply.
2. Add a GCS backend for the state (see `DAY6.md`).
3. Add the missing parts: a database (Cloud SQL) and something to run the worker, such as a Cloud Run worker pool. Their accounts and access are ready, the services aren't.
4. Apply in two steps: Cloud Run needs an image in the registry and a value in the secret before it can start. Create those first, add both by hand, then apply the rest.
5. Add a deploy job to `release.yml` that logs in with the outputs `github_provider` and `deployer_email`.
