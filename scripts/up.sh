#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd docker
require_cmd curl

did_build=0
if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  "${SCRIPT_DIR}/build-plugin-from-source.sh"
  did_build=1
fi

"${SCRIPT_DIR}/kind-up.sh"

(
  cd "${ROOT_DIR}"
  docker compose up -d --build
  if [[ "${did_build}" == "1" ]]; then
    docker compose restart grafana
  fi
)

"${SCRIPT_DIR}/configure-grafana.sh"

echo
echo "Sauron sandbox is running."
echo "Grafana:     ${GRAFANA_URL}"
echo "Sauron app:  ${GRAFANA_URL}/a/guaracloud-sauron-app"
echo "Dashboard:   ${GRAFANA_URL}/d/sauron-sandbox/sauron-sandbox"
echo "Runtime:     http://localhost:8080/health"
