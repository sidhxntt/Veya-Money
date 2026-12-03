# Every command runs from here. The app's targets live in client/Makefile, the backend's
# in server/Makefile; each name is sent to whichever file has it. `make help` lists them all.
.DEFAULT_GOAL := dev

CLIENT_TARGETS := $(shell sed -nE 's/^([a-z-]+):.*/\1/p' client/Makefile)
SERVER_TARGETS := $(filter-out help,$(shell sed -nE 's/^([a-z-]+):.*/\1/p' server/Makefile))

CLASH := $(filter $(CLIENT_TARGETS),$(SERVER_TARGETS))
$(if $(CLASH),$(error client/ and server/ both have: $(CLASH). Rename one so the root can tell them apart))

.PHONY: help dev prod $(CLIENT_TARGETS) $(SERVER_TARGETS)

## Local backend in Docker, then the debug app on the simulator, signed in to the demo account (no Face ID)
dev:
	@$(MAKE) --no-print-directory -C server up
	@until curl -sf localhost:3000/health >/dev/null; do sleep 1; done
	@$(MAKE) --no-print-directory -C client run LAUNCH_ARGS="-signInToDemo -skipLock"

## The release app on the simulator against the live backend, freshly installed (sign in with Google)
prod:
	@$(MAKE) --no-print-directory -C client run CONFIGURATION=Release FRESH=1

## List every command
help:
	@echo "Start here"
	@echo "  make dev          Local backend in Docker + the app on the simulator, signed in to the demo account"
	@echo "  make prod         The release app on the simulator against the live backend\n"
	@echo "App (client/)"
	@awk '/^## /{ if (!d) d = substr($$0, 4); next } /^[a-z-]+:/{ if (d) { split($$0, t, ":"); printf "  make %-12s %s\n", t[1], d } } { d = "" }' client/Makefile
	@echo "\nBackend (server/, in Docker)"
	@awk -F':.*## ' '/^[a-z-]+:.*## / && $$1 != "help" { printf "  make %-12s %s\n", $$1, $$2 }' server/Makefile

$(CLIENT_TARGETS):
	@$(MAKE) --no-print-directory -C client $@

$(SERVER_TARGETS):
	@$(MAKE) --no-print-directory -C server $@
