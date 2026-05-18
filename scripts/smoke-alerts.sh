#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd curl
require_cmd jq

resource_base="/api/plugins/guaracloud-sauron-app/resources/api/v1"
webhook_url="http://localhost:8080/v1/alerts/grafana-webhook"

wait_for_url "http://localhost:8080/health" "Sauron runtime"

if [[ -z "${SAURON_ALERT_WEBHOOK_SECRET:-}" ]]; then
  echo "Missing SAURON_ALERT_WEBHOOK_SECRET in environment/.env" >&2
  exit 1
fi

timestamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
group_key='sandbox-worker-pulse'
fingerprint='sandbox-fp-demo-01'

build_firing_payload() {
  local fp="$1"
  local group="$2"
  local alert_name="$3"
  local sauron_opted="$4"
  local now="$5"
  local generator
  generator="http://sandbox-grafana.local/alert-group/${group}"

  jq -n \
    --arg ts "${now}" \
    --arg group "${group}" \
    --arg generator "${generator}" \
    --arg fp "${fp}" \
    --arg alertName "${alert_name}" \
    --arg sauron "${sauron_opted}" \
    '{
      status: "firing",
      groupKey: $group,
      generatorURL: $generator,
      alerts: [
        {
          fingerprint: $fp,
          status: "firing",
          startsAt: $ts,
          endsAt: "0001-01-01T00:00:00Z",
          labels: {
            alertname: $alertName,
            sauron: $sauron,
            source: "sauron-sandbox"
          },
          annotations: {
            summary: ("Synthetic \($alertName) alert.")
          },
          valueString: "1"
        }
      ]
    }'
}

post_payload() {
  local payload="$1"
  local header="X-SAURON-ALERT-WEBHOOK-SECRET: ${SAURON_ALERT_WEBHOOK_SECRET}"
  curl -sS -X POST "${webhook_url}" \
    -H "Content-Type: application/json" \
    -H "${header}" \
    --data "${payload}"
}

common_payload="$(build_firing_payload "${fingerprint}" "${group_key}" "SauronSandboxOptedIn" "true" "${timestamp}")"
non_opted_payload="$(build_firing_payload "${fingerprint}-non-opted" "${group_key}_non_opted" "SauronSandboxNoop" "false" "${timestamp}")"

echo "Posting opted-in webhook (first time)..."
response_fire="$(post_payload "${common_payload}")"
echo "${response_fire}" | jq .

created="$(echo "${response_fire}" | jq -r '.created // empty')"
ignored="$(echo "${response_fire}" | jq -r '.ignored // empty')"
if [[ "${created}" != "true" ]]; then
  echo "Expected created=true on first opted-in fire; got created=${created} ignored=${ignored}" >&2
  exit 1
fi

echo "Posting opted-in webhook with same fingerprint (reuse path)..."
response_reuse="$(post_payload "${common_payload}")"
echo "${response_reuse}" | jq .
reused="$(echo "${response_reuse}" | jq -r '.reused // empty')"
if [[ "${reused}" != "true" ]]; then
  echo "Expected reused=true on repeated fingerprint fire." >&2
  exit 1
fi

resolved_generator="http://sandbox-grafana.local/alert-group/${group_key}"

resolved_payload="$(jq -n \
  --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  --arg group "${group_key}" \
  --arg generator "${resolved_generator}" \
  --arg fp "${fingerprint}" \
  --arg alertName "SauronSandboxOptedIn" \
  '{
    status: "resolved",
    groupKey: $group,
    generatorURL: $generator,
    alerts: [
      {
        fingerprint: $fp,
        status: "resolved",
        startsAt: $ts,
        endsAt: $ts,
        labels: {
          alertname: $alertName,
          sauron: "true",
          source: "sauron-sandbox"
        },
        annotations: {
          summary: "Synthetic resolved opted-in alert."
        },
        valueString: "1"
      }
    ]
  }')"
echo "Posting opted-in webhook resolved..."
response_resolved="$(post_payload "${resolved_payload}")"
echo "${response_resolved}" | jq .

echo "Posting non-opted webhook..."
response_ignored="$(post_payload "${non_opted_payload}")"
echo "${response_ignored}" | jq .

investigations_json="$(grafana_api GET "${resource_base}/investigations")"
count="$(echo "${investigations_json}" | jq '.length // (. | length)')"
echo "Current investigation count: ${count}"
created_id="$(echo "${response_fire}" | jq -r '.investigationIds[0] // empty')"
ignored_id="$(echo "${response_ignored}" | jq -r '.investigationIds[0] // empty')"

if [[ -n "${created_id}" && -n "${ignored_id}" ]]; then
  if [[ "${created_id}" == "${ignored_id}" ]]; then
    echo "Expected non-opted alert to ignore creating a new investigation." >&2
    exit 1
  fi
fi

if [[ -z "${created_id}" ]]; then
  echo "Could not find investigation id in first response." >&2
  exit 1
fi

echo "Smoke alert flow passed. Investigation created: ${created_id}"
echo "Smoke alerts completed."
