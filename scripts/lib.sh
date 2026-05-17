#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

load_env() {
  local env_sauron_repo="${SAURON_REPO:-}"
  local env_sauron_runtime_secret="${SAURON_RUNTIME_SECRET:-}"
  local env_grafana_url="${GRAFANA_URL:-}"
  local env_grafana_admin_user="${GRAFANA_ADMIN_USER:-}"
  local env_grafana_admin_password="${GRAFANA_ADMIN_PASSWORD:-}"
  local env_skip_build="${SKIP_BUILD:-}"
  local env_sauron_model_base_url="${SAURON_MODEL_BASE_URL:-}"
  local env_sauron_model_api_key="${SAURON_MODEL_API_KEY:-}"
  local env_sauron_model_name="${SAURON_MODEL_NAME:-}"
  local env_sauron_model_api_mode="${SAURON_MODEL_API_MODE:-}"
  local env_sauron_model_organization="${SAURON_MODEL_ORGANIZATION:-}"
  local env_sauron_model_project="${SAURON_MODEL_PROJECT:-}"

  if [[ -f "${ROOT_DIR}/.env" ]]; then
    set -a
    # shellcheck disable=SC1091
    source "${ROOT_DIR}/.env"
    set +a
  fi

  [[ -n "${env_sauron_repo}" ]] && SAURON_REPO="${env_sauron_repo}"
  [[ -n "${env_sauron_runtime_secret}" ]] && SAURON_RUNTIME_SECRET="${env_sauron_runtime_secret}"
  [[ -n "${env_grafana_url}" ]] && GRAFANA_URL="${env_grafana_url}"
  [[ -n "${env_grafana_admin_user}" ]] && GRAFANA_ADMIN_USER="${env_grafana_admin_user}"
  [[ -n "${env_grafana_admin_password}" ]] && GRAFANA_ADMIN_PASSWORD="${env_grafana_admin_password}"
  [[ -n "${env_skip_build}" ]] && SKIP_BUILD="${env_skip_build}"
  [[ -n "${env_sauron_model_base_url}" ]] && SAURON_MODEL_BASE_URL="${env_sauron_model_base_url}"
  [[ -n "${env_sauron_model_api_key}" ]] && SAURON_MODEL_API_KEY="${env_sauron_model_api_key}"
  [[ -n "${env_sauron_model_name}" ]] && SAURON_MODEL_NAME="${env_sauron_model_name}"
  [[ -n "${env_sauron_model_api_mode}" ]] && SAURON_MODEL_API_MODE="${env_sauron_model_api_mode}"
  [[ -n "${env_sauron_model_organization}" ]] && SAURON_MODEL_ORGANIZATION="${env_sauron_model_organization}"
  [[ -n "${env_sauron_model_project}" ]] && SAURON_MODEL_PROJECT="${env_sauron_model_project}"

  export SAURON_REPO="${SAURON_REPO:-/Users/victorbona/Daedalus/Sauron}"
  export SAURON_RUNTIME_SECRET="${SAURON_RUNTIME_SECRET:-dev-runtime-secret}"
  export GRAFANA_URL="${GRAFANA_URL:-http://localhost:3000}"
  export GRAFANA_ADMIN_USER="${GRAFANA_ADMIN_USER:-admin}"
  export GRAFANA_ADMIN_PASSWORD="${GRAFANA_ADMIN_PASSWORD:-admin}"
  export SKIP_BUILD="${SKIP_BUILD:-0}"
}

require_cmd() {
  local name="$1"
  if ! command -v "${name}" >/dev/null 2>&1; then
    echo "Missing required command: ${name}" >&2
    exit 1
  fi
}

wait_for_url() {
  local url="$1"
  local label="$2"
  local max_attempts="${3:-90}"

  for attempt in $(seq 1 "${max_attempts}"); do
    if curl -fsS "${url}" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done

  echo "Timed out waiting for ${label}: ${url}" >&2
  return 1
}

grafana_api() {
  local method="$1"
  local path="$2"
  shift 2

  curl -fsS \
    -u "${GRAFANA_ADMIN_USER}:${GRAFANA_ADMIN_PASSWORD}" \
    -H "Content-Type: application/json" \
    -X "${method}" \
    "$@" \
    "${GRAFANA_URL}${path}"
}
