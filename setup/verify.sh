#!/usr/bin/env bash
# Day 1 "done when" checks: every tool on PATH, docker hello-world, kind create + delete.
set -uo pipefail

fail=0
ok()  { printf '  [ok]   %-10s %s\n' "$1" "$2"; }
bad() { printf '  [FAIL] %-10s %s\n' "$1" "$2"; fail=1; }

check() {  # name, version command
  if command -v "$1" >/dev/null 2>&1; then ok "$1" "$(eval "$2" 2>&1 | head -n1)"; else bad "$1" "not on PATH"; fi
}

echo "Tools"
export NVM_DIR="$HOME/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh" >/dev/null
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$PATH:$HOME/.local/bin";; esac  # pipx (checkov)
check node      "node --version"
check npm       "npm --version"
check git       "git --version"
check gh        "gh --version"
check docker    "docker --version"
check kubectl   "kubectl version --client"
check kind      "kind version"
check helm      "helm version --short"
check terraform "terraform version"
check tflint    "tflint --version"
check trivy     "trivy --version"
check cosign    "cosign version | grep GitVersion"
check syft      "syft version | grep '^Version'"
check k6        "k6 version"
check conftest  "conftest --version"
check checkov   "checkov --version"

case "$(node --version 2>/dev/null)" in v22.*) ;; *) bad node "expected v22.x";; esac

echo; echo "WSL memory (plan: ~10 GB)"
free -h | awk '/Mem:|Swap:/ {print "  " $1, $2}'

case "$PWD" in /mnt/*) bad location "you are under /mnt; work from ~/code instead";; esac

echo; echo "docker run hello-world"
if docker run --rm hello-world 2>&1 | grep -q "Hello from Docker!"; then ok docker "hello-world works"; else bad docker "hello-world failed"; fi

echo; echo "kind create cluster / delete cluster"
if kind create cluster --name day1-check --wait 120s; then
  kubectl get nodes && ok kind "cluster came up"
  kind delete cluster --name day1-check && ok kind "cluster deleted"
else
  bad kind "create cluster failed"
  kind delete cluster --name day1-check >/dev/null 2>&1
fi

echo
if [ $fail -eq 0 ]; then echo "Day 1 setup: ALL CHECKS PASSED"; else echo "Day 1 setup: some checks failed (see [FAIL] above)"; exit 1; fi
