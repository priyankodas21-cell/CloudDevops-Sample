# Day 1 — Setup and Docker basics

**Done when:** `docker run hello-world` works, and `kind create cluster` / `kind delete cluster` both succeed.
`./setup/verify.sh` checks both, plus every tool.

---

## Part A — Windows side (admin PowerShell, needs a reboot)

`C:\Users\<you>\.wslconfig` is already written (memory=10GB, swap=4GB, swap file on E:).

**Disk layout: C: is full, so everything large goes on E:.** WSL and Docker store their data as virtual disks (`.vhdx`) that grow to tens of GB. Only the small WSL platform files and the Docker program files stay on C:.

0. **Free 10–15 GB on C: first.** Windows needs some room on C: to update and install, even when the data lives on E:. Options: *Settings → System → Storage → Temporary files*, *Cleanup recommendations*, and OneDrive → right-click folders → **Free up space**.
1. Open **PowerShell as Administrator**:
   ```powershell
   New-Item -ItemType Directory -Force E:\WSL, E:\Docker
   wsl --install --no-distribution      # WSL platform only; reboot when asked
   ```
   After the reboot (admin PowerShell again):
   ```powershell
   wsl --update
   wsl --install -d Ubuntu-24.04 --location E:\WSL\Ubuntu-24.04
   ```
   Ubuntu opens and asks for a Linux username and password. This is a new Linux account; it doesn't need to match Windows. Check where it landed: `Get-ChildItem E:\WSL\Ubuntu-24.04` should show `ext4.vhdx`.
   *If `--location` is "unknown option":* install normally, then move it with `wsl --shutdown` followed by `wsl --manage Ubuntu-24.04 --move E:\WSL\Ubuntu-24.04`.
2. Install Docker Desktop with its program files and data on E: (admin PowerShell):
   ```powershell
   winget install -e --id Docker.DockerDesktop --override "install --quiet --accept-license --installation-dir=E:\Docker\Program --wsl-default-data-root=E:\Docker\wsl"
   ```
   Start Docker Desktop, then go to **Settings → General** and tick *Use the WSL 2 based engine*. In **Settings → Resources → WSL integration**, turn on **Ubuntu-24.04**. Under **Resources → Advanced → Disk image location**, confirm it points to `E:\Docker\wsl`. Apply and restart.
3. Apply the memory limit: `wsl --shutdown`, then reopen Ubuntu.
4. VS Code: install the **WSL** extension (`ms-vscode-remote.remote-wsl`).

## Part B — Inside Ubuntu (WSL)

```bash
bash "/mnt/c/Users/Priyanko Das/OneDrive/Documents/AI Cloud&Devops/QuickOrderApp/setup/install-tools.sh"
```
This installs node 22 (nvm), gh, kubectl, kind, helm, terraform, tflint, trivy, cosign, syft, k6, conftest and checkov. It also creates **`~/code/quickorder`** in the Linux filesystem and copies these files there. **From now on, work in `~/code/quickorder`.** The OneDrive folder is only the seed copy.

Then open a **new** Ubuntu terminal:
```bash
cd ~/code/quickorder
./setup/verify.sh
code .            # opens VS Code connected to WSL
gh auth login     # GitHub account, needed from Day 4
```

## Part C — Docker basics (type these yourself)

**Learn first (15 min):**

| Concept | One-liner |
|---|---|
| Image vs container | An image is a read-only template (layers + config). A container is a running instance with a thin writable layer on top. |
| Layers | Each Dockerfile instruction adds a cached, content-addressed layer. Images share layers on disk. |
| Volumes | Storage managed by Docker that lives outside the container's lifecycle. Delete the container and the data stays. |
| Networks | On a user-defined bridge network, containers reach each other by **name** through Docker's DNS. |
| Ports | `-p 5432:5432` publishes `host:container`. Without it, only containers on the same network can connect. |

**1. Layers:**
```bash
docker pull postgres:17
docker history postgres:17          # one row per layer
docker image inspect postgres:17 --format '{{json .RootFS.Layers}}' | jq length
```
*(postgres:17, not 18. In 18 the image changed its data directory layout, and every tutorial uses the 17 path. On Day 3 we pin images by digest.)*

**2. Run Postgres with a named volume:**
```bash
docker volume create qo-pgdata
docker network create qo-net
docker run -d --name qo-pg --network qo-net \
  -e POSTGRES_PASSWORD=devonly \
  -v qo-pgdata:/var/lib/postgresql/data \
  -p 5432:5432 postgres:17
until docker exec qo-pg pg_isready -U postgres; do sleep 1; done
```

**3. Connect and write data:**
```bash
docker exec -it qo-pg psql -U postgres -c \
  "CREATE TABLE notes(id serial PRIMARY KEY, body text); INSERT INTO notes(body) VALUES ('survived');"
```

**4. Networks: connect from a second container by name, without the published port:**
```bash
docker run --rm --network qo-net -e PGPASSWORD=devonly postgres:17 \
  psql -h qo-pg -U postgres -c "SELECT * FROM notes;"
```

**5. Destroy the container, keep the volume, prove the data survives:**
```bash
docker rm -f qo-pg
docker ps -a | grep qo-pg || echo "container gone"
docker volume ls | grep qo-pgdata          # volume still here
docker run -d --name qo-pg --network qo-net -e POSTGRES_PASSWORD=devonly \
  -v qo-pgdata:/var/lib/postgresql/data -p 5432:5432 postgres:17
until docker exec qo-pg pg_isready -U postgres; do sleep 1; done
docker exec -it qo-pg psql -U postgres -c "SELECT * FROM notes;"   # 'survived' is back
```

**6. Contrast: no volume means the data is lost:**
```bash
docker run -d --name qo-tmp -e POSTGRES_PASSWORD=devonly postgres:17
# wait, create a table, `docker rm -f qo-tmp`, run again: the table is gone.
# (The image declares an anonymous volume, but a new container gets a NEW anonymous one.)
```

**Clean up:**
```bash
docker rm -f qo-pg qo-tmp; docker network rm qo-net; docker volume rm qo-pgdata
docker volume prune -f      # removes the anonymous volumes from step 6
```

## Part D — Write it down (30 min)

- `NOTES.md`: how you'd explain image vs container and volumes in an interview, plus anything that surprised you.
- `REVIEW_LOG.md`: anything in these scripts that was wrong or broke on your machine.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `docker: command not found` in Ubuntu | Docker Desktop → Resources → WSL integration → enable Ubuntu-24.04, then reopen the terminal |
| `permission denied ... docker.sock` | Restart Docker Desktop; make sure you didn't also `apt install docker.io` inside WSL |
| `kind create cluster` hangs or OOMs | `free -h` should show ~10 GB. If not, check `.wslconfig` and run `wsl --shutdown` |
| `$'\r': command not found` | CRLF line endings: `sed -i 's/\r$//' setup/*.sh` |
| GitHub API rate limit during install | Wait an hour, or run `gh auth login` first and re-run (it's idempotent) |
