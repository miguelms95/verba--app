APP := build/Verba.app

.PHONY: help build run watch install dmg

help: ## List the commands
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-8s %s\n", $$1, $$2}'

build: ## Build build/Verba.app
	@scripts/build.sh

run: build ## Build and (re)launch
	@scripts/quit.sh
	@open $(APP)

watch: ## Rebuild and relaunch when a source file changes
	@scripts/watch.sh

install: build ## Copy to /Applications and launch
	@scripts/quit.sh
	@rm -rf /Applications/Verba.app
	@ditto $(APP) /Applications/Verba.app
	@open /Applications/Verba.app
	@echo "Installed /Applications/Verba.app"

dmg: ## Package (and notarize) the dmg
	@scripts/make-dmg.sh
