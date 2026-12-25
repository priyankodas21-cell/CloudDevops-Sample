#!/usr/bin/env bash
# Pause (default) or delete the local platform.
#   scripts/down.sh            stop the containers and keep all data; scripts/up.sh resumes
#   scripts/down.sh --delete   delete the cluster, its orders, and the registry
. "$(dirname "$0")/env.sh"
CONTAINERS=("$CLUSTER-control-plane" quickorder-registry quickorder-git)
if [ "${1:-}" = --delete ]; then
  kind delete cluster --name "$CLUSTER"
  docker rm -f quickorder-registry quickorder-git >/dev/null 2>&1 || true
  docker volume rm quickorder-registry >/dev/null 2>&1 || true
  rm -f "$ROOT"/infra/local/terraform.tfstate{,.backup} # described only what was just deleted
  echo "Deleted. After scripts/up.sh, run scripts/release.sh to push an image again."
else
  docker stop "${CONTAINERS[@]}"
fi
