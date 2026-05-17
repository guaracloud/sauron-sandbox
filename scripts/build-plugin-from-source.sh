#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd npm
require_cmd go
require_cmd docker
require_cmd rsync

if [[ ! -d "${SAURON_REPO}" ]]; then
  echo "SAURON_REPO does not exist: ${SAURON_REPO}" >&2
  exit 1
fi

if [[ ! -f "${SAURON_REPO}/package.json" || ! -f "${SAURON_REPO}/src/plugin.json" ]]; then
  echo "SAURON_REPO does not look like the Sauron plugin repo: ${SAURON_REPO}" >&2
  exit 1
fi

echo "Building Sauron plugin from ${SAURON_REPO}"
(
  cd "${SAURON_REPO}"
  npm run build
  PATH="${PATH}:$(go env GOPATH)/bin" mage -v
)

runtime_context="${ROOT_DIR}/.artifacts/runtime-build-context"
rm -rf "${runtime_context}"
mkdir -p "${runtime_context}/runtime" "${runtime_context}/deploy/docker"
rsync -a "${SAURON_REPO}/package.json" "${SAURON_REPO}/package-lock.json" "${runtime_context}/"
rsync -a --delete \
  --exclude dist \
  --exclude node_modules \
  "${SAURON_REPO}/runtime/" \
  "${runtime_context}/runtime/"
rsync -a "${SAURON_REPO}/deploy/docker/runtime.Dockerfile" "${runtime_context}/deploy/docker/runtime.Dockerfile"

docker build -f "${runtime_context}/deploy/docker/runtime.Dockerfile" -t sauron-runtime:local "${runtime_context}"

plugin_dir="${ROOT_DIR}/.artifacts/grafana-plugins/guaracloud-sauron-app"
rm -rf "${plugin_dir}"
mkdir -p "${plugin_dir}"
rsync -a --delete "${SAURON_REPO}/dist/" "${plugin_dir}/"

if [[ ! -f "${plugin_dir}/plugin.json" ]]; then
  echo "Built plugin artifact is missing plugin.json: ${plugin_dir}" >&2
  exit 1
fi

echo "Copied plugin artifact to ${plugin_dir}"
