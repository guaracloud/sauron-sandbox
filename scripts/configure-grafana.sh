#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd curl
require_cmd jq

wait_for_url "${GRAFANA_URL}/api/health" "Grafana"

current_settings="$(grafana_api GET "/api/plugins/guaracloud-sauron-app/settings" 2>/dev/null || printf '{}')"
current_json_data="$(jq -c '.jsonData // {}' <<<"${current_settings}")"

model_base_url="${SAURON_MODEL_BASE_URL:-$(jq -r '.modelBaseUrl // ""' <<<"${current_json_data}")}"
model_name="${SAURON_MODEL_NAME:-$(jq -r '.modelName // ""' <<<"${current_json_data}")}"
model_api_mode="${SAURON_MODEL_API_MODE:-$(jq -r '.modelApiMode // "responses"' <<<"${current_json_data}")}"
request_timeout_ms="$(jq -r '.requestTimeoutMs // 60000' <<<"${current_json_data}")"

secure_json_data="$(jq -n \
  --arg runtimeSecret "${SAURON_RUNTIME_SECRET}" \
  --arg alertWebhookSecret "${SAURON_ALERT_WEBHOOK_SECRET:-dev-alert-webhook-secret}" \
  --arg modelApiKey "${SAURON_MODEL_API_KEY:-}" \
  --arg modelOrganization "${SAURON_MODEL_ORGANIZATION:-}" \
  --arg modelProject "${SAURON_MODEL_PROJECT:-}" \
  '{
    runtimeSharedSecret: $runtimeSecret,
    alertWebhookSecret: $alertWebhookSecret
  }
  + (if $modelApiKey != "" then { modelApiKey: $modelApiKey } else {} end)
  + (if $modelOrganization != "" then { modelOrganization: $modelOrganization } else {} end)
  + (if $modelProject != "" then { modelProject: $modelProject } else {} end)')"

settings_payload="$(jq -n \
  --arg modelBaseUrl "${model_base_url}" \
  --arg modelName "${model_name}" \
  --arg modelApiMode "${model_api_mode}" \
  --argjson requestTimeoutMs "${request_timeout_ms}" \
  --argjson secureJsonData "${secure_json_data}" \
  --arg runtimeSecret "${SAURON_RUNTIME_SECRET}" \
  --arg alertWebhookSecret "${SAURON_ALERT_WEBHOOK_SECRET:-dev-alert-webhook-secret}" \
  '{
    enabled: true,
    pinned: true,
    jsonData: {
      runtimeUrl: "http://sauron-runtime:8080",
      modelBaseUrl: $modelBaseUrl,
      modelName: $modelName,
      modelApiMode: $modelApiMode,
      requestTimeoutMs: $requestTimeoutMs
    },
    secureJsonData: $secureJsonData
  }')"

printf "%s" "${settings_payload}" | grafana_api POST "/api/plugins/guaracloud-sauron-app/settings" --data-binary @- >/dev/null

grafana_api POST "/api/admin/provisioning/dashboards/reload" --data '{}' >/dev/null || true

echo "Configured Sauron plugin settings in Grafana."
echo "Open ${GRAFANA_URL}/a/guaracloud-sauron-app"
