# Veya Money backend. Everything runs in Docker; you only need Docker Desktop.
.PHONY: help env up observe down stop logs ps deps migrate migration seed seed-export wipe reset test psql redis sh tools typecheck image

help:        ## Show this list
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-10s %s\n", $$1, $$2}'

env:         ## Create .env from .env.example (once)
	@test -f .env || cp .env.example .env && echo ".env ready"

up: env      ## Start everything (API on :3000). The API seeds the demo account itself on start.
	docker compose up -d --build
	@echo "\nAPI      http://localhost:3000/health\nStorage  http://localhost:9001  (veyamoney / veyamoney-secret)\nSign in  the demo account: \"Use the demo account\" on the simulator's sign-in screen (debug builds)"

observe: env ## Start everything plus Grafana, Prometheus and Loki (dashboard on :3001)
	LOG_PRETTY=false docker compose --profile observability up -d --build
	@echo "\nGrafana     http://localhost:3001  (the Veya Money dashboard)\nPrometheus  http://localhost:9090\nAlloy       http://localhost:12345"
	@open http://localhost:3001 2>/dev/null || true

down:        ## Stop and remove containers (keeps data)
	docker compose --profile observability down

stop: down

logs:        ## Follow API and worker logs
	docker compose logs -f api worker

ps:          ## What's running
	docker compose ps

deps:        ## Reinstall node_modules in the containers after package.json changes
	docker compose run --rm --no-deps migrate npm ci
	docker compose restart api worker

migrate:     ## Apply migrations
	docker compose run --rm migrate

migration:   ## Make a new migration from schema.prisma changes: make migration name=add_x
	docker compose run --rm migrate npx prisma migrate dev --name $(name)

seed:        ## Put the demo account back exactly as prisma/seed-data.json has it (undoes changes made in the app)
	docker compose exec -e SEED_RESTORE=1 api npm run db:seed

seed-export: ## Save the demo account as it is now into prisma/seed-data.json
	docker compose exec api npm run db:export

wipe:        ## Empty the demo account but keep the user: removes its records and groups (make seed brings them back)
	docker compose exec -T postgres psql -U veyamoney veyamoney -v ON_ERROR_STOP=1 -c "$(WIPE_SQL)"

reset:       ## Wipe all data (Postgres, Redis, storage) and start fresh
	docker compose down -v
	$(MAKE) up

test:        ## Run the integration tests in Docker
	docker compose --profile test run --rm test

typecheck:   ## Type-check
	docker compose exec api npm run typecheck

psql:        ## Open psql
	docker compose exec postgres psql -U veyamoney veyamoney

redis:       ## Open redis-cli
	docker compose exec redis redis-cli

sh:          ## Shell in the API container
	docker compose exec api sh

tools:       ## Start Adminer on http://localhost:8080
	docker compose --profile tools up -d adminer

image:       ## Build the production image
	docker build --target prod -t veyamoney-api .

# Records are marked deleted (not removed) and moved past every sync cursor, so the app drops them on its
# next pull. The _seed marker stays, so the API doesn't reseed the account on its next start.
DEMO_PHONE ?= +919876543210
WIPE_SQL = BEGIN; \
  UPDATE records SET deleted = true, version = version + 1, updated_at = now(), seq = nextval('records_seq') \
    WHERE user_id = (SELECT id FROM users WHERE phone = '$(DEMO_PHONE)') AND entity <> '_seed' AND NOT deleted; \
  DELETE FROM groups WHERE created_by = (SELECT id FROM users WHERE phone = '$(DEMO_PHONE)'); \
  COMMIT;
