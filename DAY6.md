# Day 6 — Terraform basics, locally

**Done when:** `terraform apply` brings the stack up from nothing, and `destroy` removes it cleanly.

The code is in `infra/docker/`, not `infra/local/`. That folder manages the live kind platform, so a `destroy` there would delete Argo CD, monitoring and the registry. **Only run today's commands inside `infra/docker`.**

## Learn

| Word | Meaning | Here |
|---|---|---|
| Provider | Plugin that talks to one system | `kreuzwerker/docker` |
| Resource | One thing Terraform manages | `docker_container.app` |
| Variable | An input | `app_image`, `app_port` |
| Output | A value it hands back | `app_url` |
| Module | A reusable folder of resources | `modules/postgres` |
| State | Terraform's record of what it created | `terraform.tfstate` |
| Plan / apply | Show the changes / make them | |
| Drift | Reality no longer matches the state | You deleted a container by hand |

State holds the database password in plain text, even though outputs show `<sensitive>`. That's why it is gitignored.

## Run it

The GHCR package must be public, or run `docker login ghcr.io` first with a token that has `read:packages`.

```bash
cd ~/code/quickorder/infra/docker
terraform init
terraform plan
terraform apply
curl localhost:3100/readyz
terraform plan               # "No changes": the code and reality match
```

## Experiments

**1. Look at the state**
```bash
terraform state list
terraform state show module.postgres.docker_volume.data
```

**2. Drift**
```bash
docker rm -f quickorder-tf-app
terraform plan               # 1 to add: it noticed
terraform apply              # puts it back
```

**3. `prevent_destroy`.** In `modules/postgres/main.tf`, add this inside `docker_volume "data"`:
```hcl
lifecycle { prevent_destroy = true }
```
Run `terraform destroy`: it stops with "Instance cannot be destroyed" and removes nothing. Take the line out again, or the final destroy can't work. It guards against Terraform only: `docker volume rm` and deleting the whole block from the code both get past it.

**4. Clean up.** This deletes this stack's orders.
```bash
terraform destroy
docker ps -a --filter name=quickorder-tf   # empty
```

## Moving code into a module

Moving Postgres into a module changes its address, from `docker_container.db` to `module.postgres.docker_container.this`. On a running stack, Terraform would read that as "delete the old one, create a new one", and the data would go too. A `moved` block says it is the same thing:

```hcl
moved {
  from = docker_container.db
  to   = module.postgres.docker_container.this
}
```

This stack had the module from the start, so it needs none.

## State in a team

Local state breaks down with two people: each has their own copy, and simultaneous applies can corrupt it. With Google Cloud Storage:

```hcl
terraform {
  backend "gcs" {
    bucket = "my-terraform-state"
    prefix = "quickorder"
  }
}
```

- **Shared:** everyone uses the same state.
- **Locked:** the GCS backend locks by itself, so a second apply fails until the first finishes. No extra database needed.
- **Recoverable:** turn on object versioning on the bucket to go back to an earlier state.
- **Private:** state contains secrets, so limit who can read the bucket.
