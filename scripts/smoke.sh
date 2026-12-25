#!/usr/bin/env bash
# Check each piece of the architecture on the live cluster. Creates one small test order.
. "$(dirname "$0")/env.sh"
API=http://localhost:8080 PROM=http://localhost:9090
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
get() { curl -fsS -m 10 "$@"; }
prom() { get "$PROM/api/v1/query" --data-urlencode "query=$1" -G | jq -r '.data.result[0].value[1] // "none"'; }

api_idempotent() {
  local key=smoke-$(date +%s%N) body='{"customerId":"smoke","items":[{"sku":"TEA","quantity":3,"unitPriceCents":450}]}'
  post() { get -X POST "$API/orders" -H 'Content-Type: application/json' -H "Idempotency-Key: $key" -d "$body"; }
  local a b; a=$(post | jq -r .id); b=$(post | jq -r .id)
  [ -n "$a" ] && [ "$a" = "$b" ] && [ "$(get "$API/orders/$a" | jq .totalCents)" = 1350 ]
}
retry() { for _ in $(seq 45); do "$@" && return 0; sleep 2; done; return 1; } # after a restart, metrics need ~1 min
argocd_state() { k -n argocd get application quickorder -o jsonpath='{.status.sync.status} {.status.health.status}{"\n"}' | grep -x 'Synced Healthy'; }
argocd_synced() { retry argocd_state; }
runs_digest_from_git() {
  local want; want=$(git -C "$CONFIG_REPO" show origin/main:apps/quickorder/kustomization.yaml | grep -oE 'sha256:[0-9a-f]{64}')
  k -n quickorder get pods -l app=quickorder --field-selector=status.phase=Running -o jsonpath='{.items[*].spec.containers[0].image}' | tr ' ' '\n' | sort -u | tee /dev/stderr | grep -qx "$IMAGE@$want"
}
signature() { cosign verify --key "$KEYS/cosign.pub" --insecure-ignore-tlog=true "$(k -n quickorder get deploy quickorder -o jsonpath='{.spec.template.spec.containers[0].image}')"; }
hpa_cpu() { k -n quickorder get hpa quickorder -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' | grep -E '^[0-9]+$'; }
hpa_reads_cpu() { retry hpa_cpu; }
pdb_allows_one() { [ "$(k -n quickorder get pdb quickorder -o jsonpath='{.status.disruptionsAllowed}')" -ge 1 ]; }
postgres_volume() { k -n quickorder get pvc data-postgres-0 -o jsonpath='{.status.phase}' | grep -x Bound; }
network_policy() { # from an unrelated pod: the API answers, its metrics port and Postgres do not
  local image; image=$(k -n quickorder get sts postgres -o jsonpath='{.spec.template.spec.containers[0].image}')
  local api db; api=$(k -n quickorder get pod -l app=quickorder --field-selector=status.phase=Running -o jsonpath='{.items[0].status.podIP}')
  db=$(k -n quickorder get pod postgres-0 -o jsonpath='{.status.podIP}')
  k -n default run "smoke-$RANDOM" --rm -i --quiet --restart=Never --image="$image" --command -- bash -c "
    t() { timeout 4 bash -c \"</dev/tcp/\$1/\$2\" 2>/dev/null && echo open || echo blocked; }
    echo \$(t $api 3000) \$(t $api 9464) \$(t $db 5432)" </dev/null | tee /dev/stderr | grep -x 'open blocked blocked'
}
targets_up() { [ "$(prom 'min(up{job="quickorder-metrics"})')" = 1 ]; }
prometheus_scrapes() { retry targets_up; }
rules_ok() {
  get "$PROM/api/v1/rules" | jq -e '[.data.groups[]|select(.name|startswith("quickorder-slo"))|.rules[]] | length == 9 and all(.health == "ok")'
}
dashboard_ok() {
  local pw; pw=$(terraform -chdir=infra/local output -raw grafana_password)
  curl -fsS -m 10 -K - http://localhost:3001/api/dashboards/uid/quickorder <<<"user = \"admin:$pw\"" | jq -e '.dashboard.panels | length == 5'
}

slo_rules_loaded() { retry rules_ok; }
grafana_dashboard() { retry dashboard_ok; }

cd "$ROOT"
JOBS=(api_idempotent argocd_synced runs_digest_from_git signature hpa_reads_cpu pdb_allows_one postgres_volume network_policy prometheus_scrapes slo_rules_loaded grafana_dashboard)
declare -A pids
for j in "${JOBS[@]}"; do (set -e; $j) >"$OUT/$j" 2>&1 </dev/null & pids[$j]=$!; done
failed=0
for j in "${JOBS[@]}"; do
  if wait "${pids[$j]}"; then echo "[ok]   $j"; else echo "[FAIL] $j"; sed 's/^/         /' "$OUT/$j" | tail -8; failed=1; fi
done
exit $failed
