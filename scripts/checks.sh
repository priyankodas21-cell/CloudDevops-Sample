#!/usr/bin/env bash
# Most of the PR gates, run locally: lint, tests, policy, SLO rule tests, Terraform. Nothing is deployed.
. "$(dirname "$0")/env.sh"
cd "$ROOT"
LOGS=$(mktemp -d)
DB=quickorder-test-db-$$
trap 'docker rm -f "$DB" >/dev/null 2>&1 || true; rm -rf "$LOGS"' EXIT

app_tests() { # throwaway in-memory Postgres on a random port, so your dev database is untouched
  docker run -d --name "$DB" --tmpfs /var/lib/postgresql/data -p 127.0.0.1::5432 \
    -e POSTGRES_USER=quickorder -e POSTGRES_PASSWORD=devonly -e POSTGRES_DB=quickorder postgres:17 >/dev/null
  local port; port=$(docker port "$DB" 5432 | head -1 | sed 's/.*://')
  # Over TCP: during first-time init Postgres only listens on its Unix socket.
  for _ in $(seq 60); do docker exec "$DB" pg_isready -q -h 127.0.0.1 -U quickorder && break; sleep 0.5; done
  DATABASE_URL="postgres://quickorder:devonly@127.0.0.1:$port/quickorder" npm test
}
lint() { npm run lint; }
gcp() { # the same checks as infra.yml; needs no cloud account
  [ -d infra/gcp/.terraform ] || terraform -chdir=infra/gcp init -backend=false -input=false
  terraform -chdir=infra/gcp validate
  tflint --chdir=infra/gcp --recursive
  conftest verify --policy policy
  find infra/gcp -name '*.tf' -not -path '*/.terraform/*' -print0 |
    xargs -0 conftest test --parser hcl2 --policy policy --namespace terraform
  checkov -d infra/gcp --framework terraform --compact --quiet
}
manifests() {
  kubectl kustomize "$CONFIG_REPO/apps/quickorder" > "$LOGS/rendered.yaml"
  [ -s "$LOGS/rendered.yaml" ] || { echo "nothing rendered"; return 1; } # conftest passes on empty input
  conftest test --policy policy "$LOGS/rendered.yaml" k8s/*.yaml
}
slo_rules() {
  mkdir "$LOGS/slo"
  kubectl kustomize "$CONFIG_REPO/apps/quickorder" | python3 -c '
import sys, yaml
rule = next(d for d in yaml.safe_load_all(sys.stdin) if d["kind"] == "PrometheusRule")
yaml.safe_dump(rule["spec"], sys.stdout)' > "$LOGS/slo/rules.yaml"
  cp "$CONFIG_REPO/tests/slo_test.yaml" "$LOGS/slo/"
  chmod -R a+rX "$LOGS"
  tar -C "$LOGS/slo" -c . | docker run -i --rm --entrypoint sh prom/prometheus:v3.17.0 \
    -c 'mkdir /tmp/t && cd /tmp/t && tar -x && promtool check rules rules.yaml && promtool test rules slo_test.yaml'
}
terraform_checks() {
  terraform fmt -check -recursive infra
  local dir
  for dir in infra/local infra/docker; do
    [ -d "$dir/.terraform" ] || terraform -chdir="$dir" init -backend=false -input=false
    terraform -chdir="$dir" validate
    tflint --chdir="$dir"
  done
}

[ -d node_modules/eslint ] || npm ci # once, before the jobs start: two of them need it
declare -A pids
for job in lint app_tests manifests slo_rules terraform_checks gcp; do
  (set -e; $job) >"$LOGS/$job.log" 2>&1 </dev/null & pids[$job]=$!
done
failed=0
for job in "${!pids[@]}"; do
  if wait "${pids[$job]}"; then echo "[ok]   $job"; else echo "[FAIL] $job"; cat "$LOGS/$job.log"; failed=1; fi
done
exit $failed
