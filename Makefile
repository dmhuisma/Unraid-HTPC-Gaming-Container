.PHONY: validate build preflight up down logs status shell

validate:
	./scripts/validate.sh

build:
	./scripts/validate.sh --build

preflight:
	./scripts/host-preflight.sh

up:
	docker compose up -d --build

down:
	docker compose down

logs:
	docker compose logs -f htpc

status:
	docker compose exec htpc htpc-status

shell:
	docker compose exec htpc bash

