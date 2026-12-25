# Shared by the other scripts (sourced, not run).
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG_REPO=${CONFIG_REPO:-$HOME/code/quickorder-config}
CONFIG_BARE=$CONFIG_REPO.git
KEYS=$HOME/.config/quickorder
IMAGE=localhost:5001/quickorder
CLUSTER=quickorder
export PATH="$HOME/.local/bin:$PATH"
if ! command -v node >/dev/null && [ -s "$HOME/.nvm/nvm.sh" ]; then set +u; . "$HOME/.nvm/nvm.sh"; set -u; fi
k() { kubectl --context "kind-$CLUSTER" "$@"; }
step() { printf '\n==> %s\n' "$*"; }
