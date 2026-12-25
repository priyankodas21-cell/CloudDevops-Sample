#!/usr/bin/env bash
# Print the local URLs and logins.
. "$(dirname "$0")/env.sh"
cat <<TXT

Orders API   http://localhost:8080
Argo CD      http://localhost:8081   admin / $(k -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
Grafana      http://localhost:3001   admin / $(terraform -chdir="$ROOT/infra/local" output -raw grafana_password)
Prometheus   http://localhost:9090
TXT
