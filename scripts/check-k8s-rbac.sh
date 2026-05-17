#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"
load_env

require_cmd kubectl

context="kind-sauron-sandbox"
subject="system:serviceaccount:sauron:sauron-runtime"
subject_args=(
  --as="${subject}"
  --as-group=system:serviceaccounts
  --as-group=system:serviceaccounts:sauron
  --as-group=system:authenticated
)

must_allow() {
  local description="$1"
  local answer
  shift
  answer="$(kubectl --context "${context}" auth can-i "${subject_args[@]}" "$@" 2>/dev/null || true)"
  if [[ "${answer}" == "yes" ]]; then
    echo "ALLOW ok: ${description}"
    return
  fi
  echo "Expected allow but got deny: ${description}" >&2
  exit 1
}

must_deny() {
  local description="$1"
  local answer
  shift
  answer="$(kubectl --context "${context}" auth can-i "${subject_args[@]}" "$@" 2>/dev/null || true)"
  if [[ "${answer}" == "no" ]]; then
    echo "DENY ok:  ${description}"
    return
  fi
  echo "Expected deny but got allow: ${description}" >&2
  exit 1
}

must_allow "list pods" list pods --all-namespaces
must_allow "get events" get events -n tenant-alpha
must_allow "list nodes" list nodes
must_allow "get deployments" get deployments.apps -n tenant-alpha
must_allow "list replicasets" list replicasets.apps -n tenant-alpha

must_deny "read secrets" get secrets -n tenant-alpha
must_deny "delete pods" delete pods -n tenant-alpha
must_deny "create pod exec" create pods/exec -n tenant-alpha
must_deny "patch deployments" patch deployments.apps -n tenant-alpha

echo "Sauron runtime RBAC contract is read-only."
