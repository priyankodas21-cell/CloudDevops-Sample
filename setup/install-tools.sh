#!/usr/bin/env bash
# Day 1: install the QuickOrder toolchain inside WSL2 Ubuntu, then create ~/code/quickorder.
# Safe to re-run: every tool is skipped if it is already on PATH.
# Docker itself comes from Docker Desktop on Windows (WSL integration), not from this script.
set -euo pipefail

BIN=/usr/local/bin
have() { command -v "$1" >/dev/null 2>&1; }
step() { printf '\n==> %s\n' "$*"; }
latest_tag() { curl -fsSL "https://api.github.com/repos/$1/releases/latest" | jq -r .tag_name; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

[ "$(uname -m)" = x86_64 ] || { echo "This script assumes x86_64."; exit 1; }
grep -qi microsoft /proc/version || echo "Warning: this doesn't look like WSL. Continuing anyway."
case "$PWD" in /mnt/*) echo "Note: run your daily work from ~/code, not /mnt/c (much faster).";; esac

step "Base packages"
sudo apt-get update -y
sudo apt-get install -y ca-certificates curl gnupg unzip jq git pipx python3-venv
sudo install -m 0755 -d /etc/apt/keyrings
CODENAME=$(. /etc/os-release && echo "$VERSION_CODENAME")
ARCH=$(dpkg --print-architecture)

step "APT repos: GitHub CLI, HashiCorp (terraform), Aqua (trivy)"
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
  | sudo tee /etc/apt/keyrings/githubcli.gpg >/dev/null
echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" \
  | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor --yes -o /etc/apt/keyrings/hashicorp.gpg
echo "deb [arch=$ARCH signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $CODENAME main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
curl -fsSL https://aquasecurity.github.io/trivy-repo/deb/public.key | sudo gpg --dearmor --yes -o /etc/apt/keyrings/trivy.gpg
echo "deb [signed-by=/etc/apt/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" \
  | sudo tee /etc/apt/sources.list.d/trivy.list >/dev/null
sudo chmod a+r /etc/apt/keyrings/*.gpg
sudo apt-get update -y
sudo apt-get install -y gh terraform trivy

step "Node 22 via nvm"
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] || curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
set +u; . "$NVM_DIR/nvm.sh"; nvm install 22; nvm alias default 22; set -u

step "kubectl (current stable)"
if ! have kubectl; then
  V=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
  curl -fsSLo "$TMP/kubectl" "https://dl.k8s.io/release/$V/bin/linux/amd64/kubectl"
  sudo install -m 0755 "$TMP/kubectl" "$BIN/kubectl"
fi

step "kind (plan needs v0.24+ for built-in NetworkPolicy)"
if ! have kind; then
  curl -fsSLo "$TMP/kind" https://github.com/kubernetes-sigs/kind/releases/latest/download/kind-linux-amd64
  sudo install -m 0755 "$TMP/kind" "$BIN/kind"
fi

step "helm"
if ! have helm; then
  V=$(latest_tag helm/helm)
  curl -fsSL "https://get.helm.sh/helm-$V-linux-amd64.tar.gz" | tar -xz -C "$TMP"
  sudo install -m 0755 "$TMP/linux-amd64/helm" "$BIN/helm"
fi

step "tflint"
if ! have tflint; then
  curl -fsSLo "$TMP/tflint.zip" https://github.com/terraform-linters/tflint/releases/latest/download/tflint_linux_amd64.zip
  unzip -o -q "$TMP/tflint.zip" -d "$TMP"
  sudo install -m 0755 "$TMP/tflint" "$BIN/tflint"
fi

step "cosign"
if ! have cosign; then
  curl -fsSLo "$TMP/cosign" https://github.com/sigstore/cosign/releases/latest/download/cosign-linux-amd64
  sudo install -m 0755 "$TMP/cosign" "$BIN/cosign"
fi

step "syft"
if ! have syft; then
  V=$(latest_tag anchore/syft)
  curl -fsSL "https://github.com/anchore/syft/releases/download/$V/syft_${V#v}_linux_amd64.tar.gz" | tar -xz -C "$TMP" syft
  sudo install -m 0755 "$TMP/syft" "$BIN/syft"
fi

step "k6"
if ! have k6; then
  V=$(latest_tag grafana/k6)
  curl -fsSL "https://github.com/grafana/k6/releases/download/$V/k6-$V-linux-amd64.tar.gz" | tar -xz -C "$TMP"
  sudo install -m 0755 "$TMP/k6-$V-linux-amd64/k6" "$BIN/k6"
fi

step "conftest"
if ! have conftest; then
  V=$(latest_tag open-policy-agent/conftest)
  curl -fsSL "https://github.com/open-policy-agent/conftest/releases/download/$V/conftest_${V#v}_Linux_x86_64.tar.gz" | tar -xz -C "$TMP" conftest
  sudo install -m 0755 "$TMP/conftest" "$BIN/conftest"
fi

step "checkov (pipx)"
pipx ensurepath >/dev/null
have checkov || pipx install checkov

step "Project folder ~/code/quickorder (Linux filesystem)"
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DEST="$HOME/code/quickorder"
mkdir -p "$DEST"
for f in setup NOTES.md REVIEW_LOG.md DAY1.md .gitignore .gitattributes; do
  [ -e "$DEST/$f" ] || cp -r "$SRC/$f" "$DEST/"
done
find "$DEST/setup" -name '*.sh' -exec sed -i 's/\r$//' {} + -exec chmod +x {} +
[ -d "$DEST/.git" ] || git -C "$DEST" init -q -b main

step "Docker check"
if have docker && docker info >/dev/null 2>&1; then
  echo "Docker reachable: $(docker version --format '{{.Server.Version}}')"
else
  echo "Docker NOT reachable. In Docker Desktop: Settings > Resources > WSL integration > enable Ubuntu, then reopen this terminal."
fi

printf '\nDone. Open a NEW terminal (so PATH picks up nvm and pipx), then run:\n  cd ~/code/quickorder && ./setup/verify.sh\n'
