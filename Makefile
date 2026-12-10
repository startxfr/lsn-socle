# Offline checks of the collection startx.lasuite_socle (ADR-0002, ADR-0004).
# Nothing here calls a cloud API, a state backend or a cluster.

COLLECTION_NS   := startx
COLLECTION_NAME := lasuite_socle
BUILD_DIR       := build
SANITY_ROOT     := $(BUILD_DIR)/ansible_collections/$(COLLECTION_NS)/$(COLLECTION_NAME)
# ansible-test needs a container engine (--docker works with podman) or --venv.
SANITY_OPTS     ?= --docker
TOFU            ?= tofu
# Every directory under extensions/tofu that holds .tf files is checked.
TOFU_DIRS        = $(sort $(dir $(wildcard extensions/tofu/*/*.tf extensions/tofu/*/*/*.tf)))

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

.PHONY: check
check: lint sanity tofu-fmt tofu-validate ## Run every offline check (what CI runs)

.PHONY: lint
lint: ## ansible-lint on the collection
	ansible-lint

.PHONY: sanity
sanity: ## ansible-test sanity, on a copy laid out as ansible_collections/startx/lasuite_socle
	rm -rf $(SANITY_ROOT)
	mkdir -p $(SANITY_ROOT)
	git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t $(SANITY_ROOT)
	cd $(SANITY_ROOT) && ansible-test sanity $(SANITY_OPTS) -v

.PHONY: tofu-fmt
tofu-fmt: ## tofu fmt -check on extensions/tofu and tests/tofu
	$(TOFU) fmt -check -recursive -diff tests/tofu
	@if [ -z "$(TOFU_DIRS)" ]; then echo "no OpenTofu code in extensions/tofu yet"; else \
	  $(TOFU) fmt -check -recursive -diff extensions/tofu; fi

.PHONY: tofu-validate
tofu-validate: ## tofu init -backend=false and validate, for each module and target
	@if [ -z "$(TOFU_DIRS)" ]; then echo "no OpenTofu code yet"; else \
	  for d in $(TOFU_DIRS); do \
	    echo "== $$d"; \
	    $(TOFU) -chdir=$$d init -backend=false -input=false -no-color >/dev/null && \
	    $(TOFU) -chdir=$$d validate -no-color || exit 1; \
	  done; fi

.PHONY: test-tofu
test-tofu: ## Offline test of the role tofu (plan and apply of a root without provider or cloud); needs OpenTofu
	rm -rf $(SANITY_ROOT)
	mkdir -p $(SANITY_ROOT)
	git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t $(SANITY_ROOT)
	ANSIBLE_COLLECTIONS_PATH=$(abspath $(BUILD_DIR)) LSN_SOCLE_TEST_OUT=$$(mktemp -d) \
	  ansible-playbook $(SANITY_ROOT)/tests/tofu/test.yml -e tofu_binary=$(TOFU)

.PHONY: test-openshift-install
test-openshift-install: ## Offline test of the role openshift_install (install-config and refusals; no cloud, no download)
	rm -rf $(SANITY_ROOT)
	mkdir -p $(SANITY_ROOT)
	git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t $(SANITY_ROOT)
	ANSIBLE_COLLECTIONS_PATH=$(abspath $(BUILD_DIR)) LSN_SOCLE_TEST_OUT=$$(mktemp -d) \
	  ansible-playbook $(SANITY_ROOT)/tests/openshift_install/test.yml

.PHONY: test
test: test-tofu test-openshift-install ## Every offline role test

.PHONY: build
build: ## Build the collection tarball into build/
	ansible-galaxy collection build --force --output-path $(BUILD_DIR)

.PHONY: clean
clean: ## Remove build/, .ansible/ and the .terraform folders of extensions/tofu
	rm -rf $(BUILD_DIR) .ansible
	find extensions -type d -name .terraform -prune -exec rm -rf {} + 2>/dev/null || true
