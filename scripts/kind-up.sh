#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd kind
require_cmd kubectl

if ! kind get clusters | grep -qx "sauron-sandbox"; then
  kind create cluster --name sauron-sandbox --config "${ROOT_DIR}/kind/cluster.yaml"
fi

kubectl --context kind-sauron-sandbox apply -f "${ROOT_DIR}/kind/sauron-runtime-rbac.yaml"
kubectl --context kind-sauron-sandbox apply -f "${ROOT_DIR}/kind/demo-workloads.yaml"

echo "Kind cluster is ready: kind-sauron-sandbox"

