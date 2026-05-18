.PHONY: build up configure smoke smoke-alerts kind rbac down reset logs status

build:
	./scripts/build-plugin-from-source.sh

up:
	./scripts/up.sh

configure:
	./scripts/configure-grafana.sh

smoke:
	./scripts/smoke-test.sh

smoke-alerts:
	./scripts/smoke-alerts.sh

kind:
	./scripts/kind-up.sh

rbac:
	./scripts/check-k8s-rbac.sh

down:
	docker compose down

reset:
	./scripts/reset.sh

logs:
	docker compose logs -f --tail=200

status:
	docker compose ps
	kubectl --context kind-sauron-sandbox get pods -A || true
