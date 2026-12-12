# Convenience targets for the n8n + Postgres stack.
SHELL := /bin/bash

.PHONY: up down stop start restart ps logs backup update update-force status \
        install-autoupdate uninstall-autoupdate

up: ## Start the stack
	docker compose up -d

down: ## Stop and remove containers (data kept)
	docker compose down

stop: ## Stop containers (data kept)
	docker compose stop

start: ## Start stopped containers
	docker compose start

restart: ## Restart the stack
	docker compose restart

ps: ## Show container status
	docker compose ps

logs: ## Follow n8n logs
	docker compose logs -f n8n

backup: ## Dump the database + .env into ./backups
	./scripts/backup.sh

update: ## Update n8n only if 15 days have passed
	./scripts/update-if-due.sh

update-force: ## Update n8n now, ignoring the interval
	FORCE=1 ./scripts/update-if-due.sh

status: ## Show update schedule state and last backups
	@echo "Last update check: $$(date -r .state/last_run 2>/dev/null || echo never)"
	@echo "Backups:"; ls -1ht backups 2>/dev/null | head -5 || true

install-autoupdate: ## Install the daily launchd update check
	./scripts/install-launchd.sh

uninstall-autoupdate: ## Remove the launchd update check
	./scripts/uninstall-launchd.sh
