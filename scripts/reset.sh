#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

(
  cd "${ROOT_DIR}"
  docker compose down -v --remove-orphans
)

if [[ "${KEEP_KIND:-0}" != "1" ]] && command -v kind >/dev/null 2>&1; then
  if kind get clusters | grep -qx "sauron-sandbox"; then
    kind delete cluster --name sauron-sandbox
  fi
fi

rm -rf "${ROOT_DIR}/.artifacts/grafana-plugins"
mkdir -p "${ROOT_DIR}/.artifacts/grafana-plugins" "${ROOT_DIR}/.artifacts/logs"

echo "Sandbox reset complete."

