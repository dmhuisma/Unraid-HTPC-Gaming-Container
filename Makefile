.PHONY: validate build preflight up up-dev down logs status shell

DEV_COMPOSE = docker compose -f compose.yaml -f compose.build.yaml

validate:
	./scripts/validate.sh

build:
	./scripts/validate.sh --build

preflight:
	./scripts/host-preflight.sh

# Run the published GHCR image.
up:
	docker compose pull
	docker compose up -d

# Build from this checkout and run it.
up-dev:
	$(DEV_COMPOSE) up -d --build

down:
	docker compose down

logs:
	docker compose logs -f htpc

status:
	docker compose exec htpc htpc-status

shell:
	docker compose exec htpc bash
