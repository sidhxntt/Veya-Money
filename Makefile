# Every command runs from here. The app's targets live in client/Makefile, the backend's
# in server/Makefile; each name is sent to whichever file has it. `make help` lists them all.
.DEFAULT_GOAL := run

CLIENT_TARGETS := $(shell sed -nE 's/^([a-z-]+):.*/\1/p' client/Makefile)
SERVER_TARGETS := $(filter-out help,$(shell sed -nE 's/^([a-z-]+):.*/\1/p' server/Makefile))

CLASH := $(filter $(CLIENT_TARGETS),$(SERVER_TARGETS))
$(if $(CLASH),$(error client/ and server/ both have: $(CLASH). Rename one so the root can tell them apart))

.PHONY: help $(CLIENT_TARGETS) $(SERVER_TARGETS)

## List every command
help:
	@echo "App (client/)"
	@awk '/^## /{ if (!d) d = substr($$0, 4); next } /^[a-z-]+:/{ if (d) { split($$0, t, ":"); printf "  make %-12s %s\n", t[1], d } } { d = "" }' client/Makefile
	@echo "\nBackend (server/, in Docker)"
	@awk -F':.*## ' '/^[a-z-]+:.*## / && $$1 != "help" { printf "  make %-12s %s\n", $$1, $$2 }' server/Makefile

$(CLIENT_TARGETS):
	@$(MAKE) --no-print-directory -C client $@

$(SERVER_TARGETS):
	@$(MAKE) --no-print-directory -C server $@
