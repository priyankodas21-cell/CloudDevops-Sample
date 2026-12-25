#!/usr/bin/env bash
# Create or repair the local platform. Safe to re-run, for example after a reboot.
. "$(dirname "$0")/env.sh"

step "Config repo"
if [ ! -d "$CONFIG_REPO/.git" ]; then
  [ -d "$CONFIG_BARE" ] || { echo "Neither $CONFIG_REPO nor $CONFIG_BARE is a Git repo"; exit 1; }
  git clone -q "$CONFIG_BARE" "$CONFIG_REPO"
fi
if [ ! -d "$CONFIG_BARE" ]; then
  git clone -q --bare "$CONFIG_REPO" "$CONFIG_BARE"
  git -C "$CONFIG_REPO" remote get-url origin >/dev/null 2>&1 || git -C "$CONFIG_REPO" remote add origin "$CONFIG_BARE"
fi

step "kind cluster"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  docker start "$CLUSTER-control-plane" >/dev/null
  # Start these too: Terraform would otherwise replace a stopped container.
  docker start quickorder-registry quickorder-git >/dev/null 2>&1 || true # absent on a first run
  until k get --raw /readyz >/dev/null 2>&1; do sleep 1; done
  echo "already exists, running"
else
  (cd "$ROOT/infra/local" && kind create cluster --config kind-config.yaml --wait 120s)
fi

step "Helm charts"
# Not left to Helm: some GitHub download servers can be unreachable, and Helm then hangs for
# minutes. curl gives up on one after 5s and tries the next.
mkdir -p "$ROOT/infra/local/.charts"
while read -r sha url; do
  [[ $sha == \#* ]] && continue
  file=$ROOT/infra/local/.charts/${url##*/}
  if ! sha256sum -c --status <<<"$sha  $file" 2>/dev/null; then
    curl -fsSL --connect-timeout 5 --max-time 60 --retry 8 --retry-delay 1 --retry-all-errors -o "$file" "$url"
    sha256sum -c --quiet <<<"$sha  $file"
  fi
done < "$ROOT/infra/local/charts.txt"

step "Platform (Terraform)"
export TF_VAR_config_repo_dir=$CONFIG_BARE TF_VAR_host_uid=$(id -u)
terraform -chdir="$ROOT/infra/local" init -input=false >/dev/null
terraform -chdir="$ROOT/infra/local" apply -input=false -auto-approve

"$ROOT/scripts/urls.sh"
