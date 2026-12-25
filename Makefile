.PHONY: validate install uninstall reinstall check-upstream test test-fast test-hook test-context-hook test-install test-install-remote test-setup-profile test-codex-plugin test-apply-extensions test-permissions test-detach test-workflow-setup test-generated-trees test-walkthrough test-statusline test-config-booleans test-flow-state test-ship-state test-adapt test-codex-progress test-worktree test-preserve-templates test-multi-harness test-compliance-gate release migrate sync-scripts sync-scripts-check help

MARKETPLACE := spex-plugin-development
PLUGIN := spex@$(MARKETPLACE)

# Legacy names (pre-3.0.0)
OLD_MARKETPLACE := sdd-plugin-development
OLD_PLUGIN := sdd@$(OLD_MARKETPLACE)

validate:
	claude plugin validate ./
	claude plugin validate ./spex/

# Every suite except the marketplace one, which uninstalls the real plugin.
# JOBS=N runs N suites at once.
JOBS ?= 1
test:
	@tests/run-suites.sh -j $(JOBS)

# The suites that ship and deep review run after each task and fix round. They
# prefer this target to `test`. A merge still needs `make test`.
test-fast:
	@tests/run-suites.sh --fast -j $(JOBS)

test-setup-profile:
	python3 -m unittest tests/test_setup_profile.py

test-codex-project:
	python3 -m unittest tests/test_codex_project.py

test-codex-plugin:
	@tests/test_cc_spex_codex_plugin.sh

test-apply-extensions:
	@tests/test_apply_extensions.sh

test-permissions:
	@tests/test_permissions.sh
test-detach:
	@tests/test_spex_detach.sh
	@tests/test_detach_config_preserve.sh
	@tests/test_init_detach.sh

test-workflow-setup:
	@tests/test_workflow_setup.sh

test-generated-trees:
	@tests/test_generated_trees.sh

test-ship-state:
	@tests/test_ship_state.sh
	@tests/test_resume_paused.sh

test-statusline:
	@tests/test_ship_statusline.sh

test-config-booleans:
	@tests/test_config_booleans.sh

test-flow-state:
	@tests/test_flow_state.sh

test-adapt:
	@tests/test_adapt_ship_progress.sh

test-codex-progress:
	python3 -m unittest tests/test_codex_progress.py

test-worktree:
	@tests/test_worktree.sh
	@tests/test_init_worktrees_git.sh
	@tests/test_ensure_git_extension.sh

test-preserve-templates:
	@tests/test_preserve_templates.sh

test-multi-harness:
	@tests/test_multi_harness.sh

test-compliance-gate:
	@tests/test_compliance_gate.sh

test-walkthrough:
	@tests/test_runbook_status.sh
	@tests/test_runbook_check.sh
	@tests/test_runbook_fixture.sh
	@tests/test_runbook_clip.sh
	@tests/test_finish_preserve_specs.sh
	@tests/test_verify_record.sh
	@tests/test_verify_gate.sh

migrate:
	@# Remove old sdd plugin and marketplace from pre-3.0.0 installations
	@if claude plugin list 2>/dev/null | grep -q "$(OLD_PLUGIN)"; then \
		echo "Removing old sdd plugin..."; \
		claude plugin rm $(OLD_PLUGIN) 2>/dev/null || true; \
	fi
	@if claude plugin marketplace list 2>/dev/null | grep -q "$(OLD_MARKETPLACE)"; then \
		echo "Removing old sdd marketplace..."; \
		claude plugin marketplace rm $(OLD_MARKETPLACE) 2>/dev/null || true; \
	fi

install: migrate
	@# Add or update marketplace
	@if claude plugin marketplace add ./ 2>&1 | grep -q "already installed"; then \
		echo "Updating marketplace..."; \
		claude plugin marketplace update $(MARKETPLACE); \
	else \
		echo "Marketplace added."; \
	fi
	@# Install or reinstall plugin
	@if claude plugin list 2>/dev/null | grep -q "$(PLUGIN)"; then \
		echo "Plugin already installed, reinstalling..."; \
		claude plugin rm $(PLUGIN) 2>/dev/null || true; \
	fi
	claude plugin install $(PLUGIN)

uninstall:
	@echo "Removing plugin..."
	@claude plugin rm $(PLUGIN) 2>/dev/null || echo "Plugin not installed"
	@echo "Removing marketplace..."
	@claude plugin marketplace rm $(MARKETPLACE) 2>/dev/null || echo "Marketplace not installed"

reinstall: uninstall install

test-hook:
	@echo "Testing context-hook.py..."
	@echo '{"prompt":"/spex:init","session_id":"test","cwd":"/tmp","hook_event_name":"UserPromptSubmit"}' | \
		python3 spex/scripts/hooks/context-hook.py

test-context-hook:
	python3 -m unittest tests/test_context_hook.py

test-install:
	@./tests/test_marketplace_install.sh --local

test-install-remote:
	@./tests/test_marketplace_install.sh

release: validate sync-scripts-check test test-install
	@VERSION=$$(cat VERSION 2>/dev/null | tr -d '[:space:]'); \
	if [ -z "$$VERSION" ]; then \
		echo "Error: VERSION file not found or empty"; exit 1; \
	fi; \
	case "$$VERSION" in \
		*-dev*) echo "Error: Cannot release a dev version ($$VERSION). Remove -dev suffix from VERSION first."; exit 1;; \
	esac; \
	if git tag -l "v$$VERSION" | grep -q .; then \
		echo "Error: Tag v$$VERSION already exists"; exit 1; \
	fi; \
	echo "Releasing v$$VERSION..."; \
	echo ""; \
	echo "Updating version to $$VERSION in marketplace.json, plugin.json (Claude and Codex), setup.yml, bundle.yml, and spex/VERSION..."; \
	tmp=$$(mktemp); \
	jq --arg v "$$VERSION" '(.plugins[] | select(.name == "spex")).version = $$v' .claude-plugin/marketplace.json > "$$tmp" && mv "$$tmp" .claude-plugin/marketplace.json; \
	tmp=$$(mktemp); \
	jq --arg v "$$VERSION" '.version = $$v' spex/.claude-plugin/plugin.json > "$$tmp" && mv "$$tmp" spex/.claude-plugin/plugin.json; \
	tmp=$$(mktemp); \
	jq --arg v "$$VERSION" '.version = $$v' spex/.codex-plugin/plugin.json > "$$tmp" && mv "$$tmp" spex/.codex-plugin/plugin.json; \
	sed -i.bak "s/^  version: \".*\"/  version: \"$$VERSION\"/" spex/setup.yml && rm -f spex/setup.yml.bak; \
	sed -i.bak "s/^  version: \".*\"/  version: \"$$VERSION\"/" spex/bundle.yml && rm -f spex/bundle.yml.bak; \
	echo "$$VERSION" > spex/VERSION; \
	git add VERSION spex/VERSION .claude-plugin/marketplace.json spex/.claude-plugin/plugin.json spex/.codex-plugin/plugin.json spex/setup.yml spex/bundle.yml; \
	git commit -m "chore: bump version to $$VERSION"; \
	echo "Creating tag v$$VERSION..."; \
	git tag "v$$VERSION"; \
	echo "Pushing release commit and tag..."; \
	git push && git push origin "v$$VERSION"; \
	echo "Creating GitHub release..."; \
	gh release create "v$$VERSION" spex/setup.yml --generate-notes; \
	echo ""; \
	PATCH=$$(echo "$$VERSION" | cut -d. -f3); \
	NEXT_PATCH=$$((PATCH + 1)); \
	NEXT_VERSION=$$(echo "$$VERSION" | cut -d. -f1,2).$$NEXT_PATCH-dev; \
	echo "Bumping VERSION to $$NEXT_VERSION..."; \
	echo "$$NEXT_VERSION" > VERSION; \
	echo "$$NEXT_VERSION" > spex/VERSION; \
	git add VERSION spex/VERSION; \
	git commit -m "chore: bump version to $$NEXT_VERSION"; \
	git push; \
	echo ""; \
	echo "Release v$$VERSION complete. VERSION bumped to $$NEXT_VERSION."
	@# test-install removes the plugin during its cleanup; install it again
	@echo ""
	@echo "Reinstalling the plugin (test-install removed it)..."
	@$(MAKE) --no-print-directory reinstall

# Script inventory: which canonical scripts (in spex/scripts/) belong to which extensions
SCRIPTS_spex := spex-flow-state.sh spex-ship-state.sh spex-ship-state.py spex-ship-statusline.sh spex-finish-context.sh spex-worktree-cwd.sh spex-runbook-status.sh spex-runbook-status.py spex-runbook-check.sh spex-runbook-check.py spex-runbook-fixture.sh spex-runbook-clip.sh spex-finish-preserve-specs.sh spex-verify-record.sh spex-persistence-model.sh
SCRIPTS_spex_gates := spex-flow-state.sh spex-closeout-gate.sh spex-compliance-gate.sh spex-runbook-status.sh spex-runbook-status.py spex-verify-record.sh
SCRIPTS_spex_collab := spex-flow-state.sh
SCRIPTS_spex_deep_review := spex-flow-state.sh detect-cc-review.sh
SCRIPTS_spex_worktrees := spex-worktree.sh
# The help text has one source; the copy ships with the core extension
HELP_SOURCE := spex/docs/help.md
HELP_COPY := spex/extensions/spex/docs/help.md
EXTENSIONS := spex spex-gates spex-collab spex-deep-review spex-worktrees

sync-scripts:
	@echo "Syncing canonical scripts to extension directories..."
	@for ext in $(EXTENSIONS); do \
		scripts=$$($(MAKE) -s _print-scripts-$$ext) || \
			{ echo "Error: no script list target for extension '$$ext'"; exit 1; }; \
		if [ -z "$$scripts" ]; then \
			echo "Error: empty script list for extension '$$ext'"; exit 1; \
		fi; \
		for actual in $$(find "spex/extensions/$$ext/scripts" -type f 2>/dev/null); do \
			relpath=$${actual#spex/extensions/$$ext/scripts/}; \
			found=false; \
			for script in $$scripts; do \
				if [ "$$script" = "$$relpath" ]; then found=true; break; fi; \
			done; \
			if [ "$$found" = false ]; then \
				echo "Pruning obsolete: $$actual"; \
				rm "$$actual"; \
			fi; \
		done; \
		for script in $$scripts; do \
			dir=$$(dirname "spex/extensions/$$ext/scripts/$$script"); \
			mkdir -p "$$dir"; \
			cp "spex/scripts/$$script" "spex/extensions/$$ext/scripts/$$script" || \
				{ echo "Error: failed to copy $$script to extension '$$ext'"; exit 1; }; \
			case "$$script" in *.sh) chmod +x "spex/extensions/$$ext/scripts/$$script";; esac; \
		done; \
	done
	@cp $(HELP_SOURCE) $(HELP_COPY)
	@echo "Script sync complete."

# Helper targets to print script lists per extension (used by sync-scripts)
_print-scripts-spex:
	@echo $(SCRIPTS_spex)
_print-scripts-spex-gates:
	@echo $(SCRIPTS_spex_gates)
_print-scripts-spex-collab:
	@echo $(SCRIPTS_spex_collab)
_print-scripts-spex-deep-review:
	@echo $(SCRIPTS_spex_deep_review)
_print-scripts-spex-worktrees:
	@echo $(SCRIPTS_spex_worktrees)

sync-scripts-check:
	@echo "Checking extension scripts against canonical sources..."
	@fail=0; \
	for ext in $(EXTENSIONS); do \
		scripts=$$($(MAKE) -s _print-scripts-$$ext) || \
			{ echo "Error: no script list target for extension '$$ext'"; exit 1; }; \
		if [ -z "$$scripts" ]; then \
			echo "Error: empty script list for extension '$$ext'"; exit 1; \
		fi; \
		for script in $$scripts; do \
			canonical="spex/scripts/$$script"; \
			copy="spex/extensions/$$ext/scripts/$$script"; \
			if [ ! -f "$$canonical" ]; then \
				echo "BROKEN: canonical source missing: $$canonical (referenced in inventory)"; \
				fail=1; \
				continue; \
			fi; \
			if [ ! -f "$$copy" ]; then \
				echo "MISSING: $$copy (source: $$canonical)"; \
				fail=1; \
			elif ! diff -q "$$canonical" "$$copy" > /dev/null 2>&1; then \
				echo "STALE: $$copy differs from $$canonical"; \
				fail=1; \
			fi; \
		done; \
		for actual in $$(find "spex/extensions/$$ext/scripts" -type f 2>/dev/null); do \
			relpath=$${actual#spex/extensions/$$ext/scripts/}; \
			found=false; \
			for script in $$scripts; do \
				if [ "$$script" = "$$relpath" ]; then found=true; break; fi; \
			done; \
			if [ "$$found" = false ]; then \
				echo "UNEXPECTED: $$actual (not in inventory for extension '$$ext')"; \
				fail=1; \
			fi; \
		done; \
	done; \
	if ! cmp -s "$(HELP_SOURCE)" "$(HELP_COPY)"; then \
		echo "STALE: $(HELP_COPY) differs from $(HELP_SOURCE)"; \
		fail=1; \
	fi; \
	if [ $$fail -eq 1 ]; then \
		echo ""; \
		echo "Extension scripts or the help file are out of sync with canonical sources."; \
		echo "Run 'make sync-scripts' to fix."; \
		exit 1; \
	fi; \
	echo "All extension scripts and the help file are in sync."

check-upstream:
	cd spex && ./scripts/check-upstream-changes.sh

help:
	@echo "Available targets:"
	@echo "  validate            - Validate plugin manifests"
	@echo "  install             - Install plugin (adds marketplace, installs/updates plugin)"
	@echo "  uninstall           - Remove plugin and marketplace"
	@echo "  reinstall           - Full uninstall and reinstall"
	@echo "  migrate             - Remove old sdd plugin/marketplace (run automatically by install)"
	@echo "  test                - Run every safe suite, one at a time (JOBS=N for N at once; tests/run-suites.sh --list)"
	@echo "  test-fast           - Run all but the eight slow suites (used by ship and deep review)"
	@echo "  test-hook           - Test the context hook"
	@echo "  test-install        - Integration test: install from local marketplace"
	@echo "  test-codex-plugin   - Test the bundled Codex plugin and \$$cc-spex-init bootstrap"
	@echo "  test-apply-extensions - Test exact extension selection (spex-apply-extensions.sh)"
	@echo "  test-multi-harness  - Test Codex and Claude Code side by side in one project"
	@echo "  test-permissions    - Test Claude permission rule apply/migrate (spex-permissions.sh)"
	@echo "  test-detach         - Test spex-detach (verify/ensure, config preserve, init refresh path)"
	@echo "  test-compliance-gate - Test the compliance gate (spex-compliance-gate.sh)"
	@echo "  test-install-remote - Integration test: install from GitHub marketplace"
	@echo "  sync-scripts        - Copy canonical scripts and the help file to the extension directories"
	@echo "  sync-scripts-check  - Verify extension scripts and the help file match their sources (used by release)"
	@echo "  release             - Full release: validate, sync-check, test, tag, push, bump to dev"
	@echo "  check-upstream      - Check for upstream superpowers changes"
