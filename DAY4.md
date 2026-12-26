# Day 4 — CI: the pull-request gates

**Done when:** a PR with a failing test is blocked, and a PR containing a fake API key is blocked.

## Learn

- **Quality gate:** an automatic check that must pass before code can merge. CI only *reports* a failure. Branch protection is what turns it into a block.
- **Why pin actions by commit SHA:** a tag such as `v7` can be moved to different code, and that code runs with your workflow's token and secrets. A commit SHA always means the same code. Dependabot keeps the SHAs current.
- **Why `GITHUB_TOKEN` is read-only by default:** every step can use it, including a compromised dependency. With `contents: read`, stolen access can't push code. A job that needs more asks for it itself, as `codeql` does.

## The gates (`.github/workflows/ci.yaml`)

| Check | Blocks a PR when |
|---|---|
| `lint` | ESLint finds an error or warning |
| `test` | A unit or integration test fails (real Postgres as a service container) |
| `dependencies` | `npm audit` finds a HIGH or CRITICAL vulnerability |
| `secrets` | gitleaks finds a key in any commit, even one deleted later |
| `dockerfile` | hadolint or Trivy finds a problem in the Dockerfile |
| `codeql` | The analysis fails to run. Blocking on its *findings* needs the extra rule below |
| `terraform` | Formatting or validation fails |
| `image` | The image doesn't build, or has a fixable HIGH or CRITICAL vulnerability |

## Turn it on in GitHub (once)

Rulesets and CodeQL are free because this repo is public. Don't also turn on CodeQL's "default setup" in the settings: it conflicts with the `codeql` job.

Once the ruleset is on, nobody can push straight to `main`, including you. Every change needs a short-lived branch and a PR.

1. Push this work on a branch, open a PR, and let the checks run. GitHub only suggests checks it has already seen.
2. **Settings > Rules > Rulesets > New branch ruleset**
   - Enforcement: **Active**. Target: **Default branch**. Bypass list: empty.
   - **Require a pull request before merging**, with 0 approvals (you can't approve your own PR).
   - **Require status checks to pass**: add all eight checks from the table.
   - **Require code scanning results**: CodeQL.
   - Keep **Block force pushes** on.
3. **Settings > Advanced Security**: turn on Dependabot alerts and security updates. The weekly version updates come from `.github/dependabot.yml`.

## Prove it (screenshot both)

Start from an up-to-date `main` after the PR above is merged.

**1. A failing test**

```bash
git switch -c demo/failing-test main
cat > test/unit/demo.test.js <<'T'
import { expect, it } from 'vitest';
it('fails on purpose', () => expect(1 + 1).toBe(3));
T
git add test/unit/demo.test.js && git commit -m "Demo: failing test" && git push -u origin HEAD
```

**2. A fake API key** (random, so it opens nothing)

```bash
git switch -c demo/fake-key main
KEY=$(openssl rand -base64 60 | tr -dc 'A-Za-z0-9' | head -c 40)
echo "export const apiKey = '$KEY';" > src/demo-key.js
git add src/demo-key.js && git commit -m "Demo: fake API key" && git push -u origin HEAD
```

gitleaks matches patterns and randomness, so it can miss keys: in a local test it caught 30 of 30 keys like this one, but only 26 of 30 made of hex digits. It is a safety net, not a reason to be careless.

Open a PR for each. Screenshot the red check together with the disabled merge button. Then close both PRs and delete the branches; never merge them.
