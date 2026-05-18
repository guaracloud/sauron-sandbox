# Sauron Sandbox

This repository runs a semi-real Sauron environment outside the Sauron source tree.

It consumes `/Users/victorbona/Daedalus/Sauron` as source, builds the Grafana plugin and runtime image, copies only the built plugin artifact into this sandbox, and starts:

- Grafana `12.4.0`
- Sauron app plugin plus nested panels
- Sauron runtime container
- Postgres runtime persistence
- Prometheus demo datasource
- Loki logs data source
- Tempo traces data source
- Kind Kubernetes cluster with demo workloads and read-only Sauron RBAC

## Requirements

- Docker running
- Node/npm, Go, and Mage prerequisites already working in the Sauron repo
- `kind`
- `kubectl`
- `jq`
- `rsync`

## Quick Start

```bash
cd /Users/victorbona/Daedalus/sauron-sandbox
cp .env.example .env
make up
```

Open:

```text
http://localhost:3000/a/guaracloud-sauron-app
```

Useful URLs:

```text
Grafana:                  http://localhost:3000
Sauron app:               http://localhost:3000/a/guaracloud-sauron-app
Sauron panels dashboard:  http://localhost:3000/d/sauron-sandbox/sauron-sandbox
Sauron runtime health:    http://localhost:8080/health
Prometheus:               http://localhost:9090
Loki:                    http://localhost:3100
Tempo:                   http://localhost:3200
```

Default local credentials:

```text
admin / admin
```

## What `make up` Does

1. Builds Sauron frontend with the repo webpack config.
2. Builds Sauron backend with Mage.
3. Builds the `sauron-runtime:local` Docker image.
4. Copies Sauron `dist/` into `.artifacts/grafana-plugins/guaracloud-sauron-app`.
5. Creates or updates the `sauron-sandbox` Kind cluster.
6. Applies demo Kubernetes workloads and read-only Sauron RBAC.
7. Starts Docker Compose.
8. Provisions Grafana plugin settings through the Grafana API.

## Alerting + Observability Smoke Test

```bash
make smoke-alerts
```

It validates synthetic alerting behavior via the runtime webhook path:

- opted-in Grafana alert creates one investigation
- repeated firing with the same fingerprint reuses the same investigation
- resolved status appends context to the existing investigation
- non-opted alert is ignored

## Manual Smoke Test

```bash
make smoke
```

The smoke test calls Sauron through the real Grafana app plugin resource path:

```text
/api/plugins/guaracloud-sauron-app/resources/api/v1/*
```

It verifies:

- Grafana is reachable.
- Sauron plugin config is complete.
- Grafana backend can reach the runtime.
- Provider config is accepted.
- Investigations can be created.
- Messages can be appended.
- Approval-gated safe writes require approval and execute once approved.
- Audit events are produced.
- Kubernetes status and read-only tool contracts are reachable.

## Manual UI Test Path

After `make up`, use Grafana:

1. Open `http://localhost:3000/a/guaracloud-sauron-app`.
2. Confirm `Overview` loads and reports configured runtime/model settings.
3. Open `Investigations`.
4. Create a new investigation.
5. Send a message.
6. Open `Approvals`.
7. Use `make smoke` or the runtime API to create a pending safe write, then approve/deny it in the UI.
8. Open `http://localhost:3000/d/sauron-sandbox/sauron-sandbox` and confirm the nested Sauron panels render.

## Kubernetes Sandbox

The Kind cluster contains namespaces and demo workloads:

```bash
kubectl --context kind-sauron-sandbox get pods -A
kubectl --context kind-sauron-sandbox get deploy -n tenant-alpha
```

Validate the Sauron runtime RBAC contract:

```bash
make rbac
```

Expected:

- can `get/list/watch` pods, events, nodes, deployments, replicasets
- cannot read secrets
- cannot delete workloads
- cannot use `pods/exec`

The current Sauron runtime Kubernetes endpoint is intentionally read-only and contract-level. The sandbox still creates a real cluster and verifies the RBAC that future live Kubernetes execution must use.

## Rebuild Only

```bash
make build
docker compose restart grafana sauron-runtime
make configure
```

Grafana must be restarted after plugin manifest changes.

## Reset

```bash
make reset
```

This removes Docker Compose volumes and deletes the Kind cluster unless `KEEP_KIND=1` is set.

```bash
KEEP_KIND=1 make reset
```

## Configuration

Copy `.env.example` to `.env` and edit:

```bash
SAURON_REPO=/Users/victorbona/Daedalus/Sauron
SAURON_RUNTIME_SECRET=dev-runtime-secret
GRAFANA_URL=http://localhost:3000
GRAFANA_ADMIN_USER=admin
GRAFANA_ADMIN_PASSWORD=admin
```

Model provider configuration is real-provider only. Set it in the Grafana Sauron app configuration page, or provide it
through sandbox environment variables before running `make up`:

```bash
SAURON_MODEL_BASE_URL=https://api.openai.com/v1
SAURON_MODEL_API_KEY=...
SAURON_MODEL_NAME=gpt-5.1
SAURON_MODEL_API_MODE=responses
```
