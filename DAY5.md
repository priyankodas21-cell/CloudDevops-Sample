# Day 5 — Release pipeline and supply chain

**Done when:** you can verify the image on your laptop and see which workflow built it, and from which commit.

## Learn

- **Build once, promote by digest:** the image that was scanned is the one that ships. Rebuilding for each environment could give different contents. A tag can be moved to another image; a digest is a hash of the image, so it can't.
- **SBOM (software bill of materials):** a list of every package in the image. When a new vulnerability is announced, you search the list instead of guessing.
- **Keyless signing:** GitHub gives the job a short-lived OIDC identity. Sigstore turns it into a certificate that says which workflow and commit it was, valid for minutes. There is no private key to store or leak. The price: each signature is written to a **public, permanent log**, including the repo name.

## The pipeline (`.github/workflows/release.yml`, on every push to `main`)

| Job | What it does |
|---|---|
| `gates` | Runs all the Day 4 checks again by calling `ci.yaml` |
| `release` | Builds once, scans, pushes to GHCR tagged with the commit SHA, records the digest, makes the SBOM, signs, verifies |
| `record` | Creates a GitHub Release with `release.json`: commit, digest, commit time and release time |

`ci.yaml` now runs on PRs only, and no longer has permission to publish.

## Prove it (after a release has run)

```bash
git switch main && git pull
bash scripts/verify-release.sh            # the latest commit
bash scripts/verify-release.sh <commit>   # any released commit
```

If GHCR says `denied` or `unauthorized`, the package is private: make it public in its package settings, or run `docker login ghcr.io` with a token that has `read:packages`.

The script checks that the signature came from `release.yml`, on `main` of this repo, **for that exact commit**. The tag only *claims* a commit; the signature proves it. See it fail by checking one commit's image against another commit:

```bash
bash scripts/verify-release.sh <other commit> ghcr.io/<owner>/<repo>@sha256:<digest>
```

## DORA lead time

`release.json` holds `leadTimeSeconds`: from the first commit in the release until it was published. It stops at *released*, not *deployed*. Argo CD deploys later, when the digest changes in the config repo.
