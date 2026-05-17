#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd curl
require_cmd jq

wait_for_url "${GRAFANA_URL}/api/health" "Grafana"
wait_for_url "http://localhost:8080/health" "Sauron runtime"

resource_base="/api/plugins/guaracloud-sauron-app/resources/api/v1"

echo "Checking Sauron config status..."
grafana_api GET "${resource_base}/config/status" | jq .

echo "Checking backend -> runtime connectivity..."
grafana_api POST "${resource_base}/config/test-runtime" --data '{}' | jq .

echo "Checking model provider configuration..."
grafana_api POST "${resource_base}/config/test-model-provider" --data '{}' | jq .

echo "Creating an investigation..."
investigation="$(
  grafana_api POST "${resource_base}/investigations" \
    --data '{"title":"Sandbox smoke investigation","createdBy":{"login":"sandbox"}}'
)"
echo "${investigation}" | jq .
investigation_id="$(echo "${investigation}" | jq -r '.id')"

echo "Appending an investigation message..."
grafana_api POST "${resource_base}/investigations/${investigation_id}/messages" \
  --data '{"content":"Sandbox smoke message through Grafana backend resources."}' | jq .

safe_write_action="$(
  jq -n --arg investigationId "${investigation_id}" '{
    actionType: "create_investigation_note",
    investigationId: $investigationId,
    note: "Approved smoke-test note."
  }'
)"

echo "Requesting approval-gated safe write..."
safe_write_request="$(
  jq -n --argjson action "${safe_write_action}" '{
    action: $action,
    requester: { login: "sandbox-smoke" }
  }'
)"
approval_response="$(grafana_api POST "${resource_base}/safe-writes" --data "${safe_write_request}")"
echo "${approval_response}" | jq .
approval_id="$(echo "${approval_response}" | jq -r '.approval.id')"

echo "Approving safe write..."
grafana_api POST "${resource_base}/approvals/${approval_id}/approve" \
  --data '{"approver":{"login":"sandbox-approver"}}' | jq .

echo "Executing approved safe write..."
execute_request="$(
  jq -n --arg approvalId "${approval_id}" --argjson action "${safe_write_action}" '{
    approvalId: $approvalId,
    action: $action,
    requester: { login: "sandbox-smoke" }
  }'
)"
grafana_api POST "${resource_base}/safe-writes" --data "${execute_request}" | jq .

echo "Checking audit events..."
grafana_api GET "${resource_base}/audit-events" | jq '.events[0:5]'

echo "Checking Kubernetes status and read-only tool contract..."
grafana_api GET "${resource_base}/kubernetes/status" | jq .
grafana_api POST "${resource_base}/kubernetes/tools/list-pods" \
  --data '{"namespace":"tenant-alpha","labelSelector":"app.kubernetes.io/part-of=sauron-sandbox"}' | jq .

echo "Smoke test passed."
echo "Open ${GRAFANA_URL}/a/guaracloud-sauron-app/investigations/${investigation_id}"

