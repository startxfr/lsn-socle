# Host helper of the collection startx.lasuite_socle.
# - Offline checks (lint, sanity, tofu fmt and validate): they run no playbook and stay on the host (ADR-0006).
# - The execution environment (ee-build, ee-check) and every playbook run (run, test-*), through
#   ansible-navigator only (ADR-0006). Nothing here calls a cloud API, except `make run`, which a person runs.

COLLECTION_NS   := startx
COLLECTION_NAME := lasuite_socle
BUILD_DIR       := build
SANITY_ROOT     := $(BUILD_DIR)/ansible_collections/$(COLLECTION_NS)/$(COLLECTION_NAME)
# ansible-test needs a container engine (--docker works with podman) or --venv.
SANITY_OPTS     ?= --docker
TOFU            ?= tofu
# Every directory under extensions/tofu that holds .tf files is checked.
TOFU_DIRS        = $(sort $(dir $(wildcard extensions/tofu/*/*.tf extensions/tofu/*/*/*.tf)))

# Execution environment (ADR-0006).
ENGINE          ?= podman
BUILDER         ?= ansible-builder
NAVIGATOR       ?= ansible-navigator
# The published image pinned by digest, read from ansible-navigator.yml (one place to change): what make run uses.
EE_PUBLISHED    := $(shell sed -n 's/^ *image: *//p' ansible-navigator.yml)
EE_IMAGE        ?= $(EE_PUBLISHED)
# The image built from the tree by make ee-build: what the tests use (make run EE_IMAGE=$(EE_LOCAL) tries a change).
EE_LOCAL        ?= localhost/lsn-socle-ee:dev
# OCI labels of the image, set at build time (CI passes EE_REVISION=$GITHUB_SHA): the revision of the tree and the build date.
EE_REVISION     ?= $(shell git rev-parse HEAD 2>/dev/null)$(shell git diff --quiet HEAD 2>/dev/null || echo -dirty)
EE_CREATED      ?= $(shell date -u +%Y-%m-%dT%H:%M:%SZ)
# Host directories, mounted at the same absolute paths (printed paths stay valid on the host).
OUTPUT_ROOT     ?= $(HOME)/.local/share/lsn-socle
CACHE_ROOT      ?= $(HOME)/.cache/lsn-socle
SECRETS_DIR     ?= $(HOME)/.config/lsn/secrets
# The AWS files the execution environment sees (ADR-0006, lsn-security E1): a directory made for the lab, with `config` and,
# only for a profile of static keys, `credentials`, plus the SSO token cache. Never the whole ~/.aws: its profiles may
# belong to other accounts. The cache holds the short-lived tokens of every SSO session of this workstation (the AWS
# CLI keeps it there whatever AWS_CONFIG_FILE says), the one trade-off left.
AWS_DIR         ?= $(HOME)/.config/lsn/aws
AWS_SSO_CACHE   ?= $(HOME)/.aws/sso/cache
NAVIGATOR_LOG   ?= $(CACHE_ROOT)/ansible-navigator.log
NAVIGATOR_BASE   = $(NAVIGATOR) run --eei $(EE_IMAGE) --lf $(NAVIGATOR_LOG)
NAVIGATOR_TEST   = $(NAVIGATOR) run --eei $(EE_LOCAL) --lf $(NAVIGATOR_LOG)
# AWS profiles inside the EE, where HOME is /root (ADR-0006): the lab directory at its host path with the files by
# environment variable, and the SSO token cache at /root/.aws/sso/cache, where the AWS CLI looks for it (no variable).
AWS_MOUNTS       = $(if $(wildcard $(AWS_DIR)/config),--eev "$(AWS_DIR):$(AWS_DIR):ro" \
                     --senv "AWS_CONFIG_FILE=$(AWS_DIR)/config" --senv "AWS_SHARED_CREDENTIALS_FILE=$(AWS_DIR)/credentials") \
                   $(if $(wildcard $(AWS_SSO_CACHE)),--eev "$(AWS_SSO_CACHE):/root/.aws/sso/cache:ro")

# make run arguments
PLAYBOOK ?=
ENV      ?=
STEP     ?=
SHA      ?=
EXTRA    ?=
# The kubeconfig of a cluster that aws_ipi did not install (gitops, check): mounted read-only, passed as socle_kubeconfig.
KUBECONFIG_FILE ?=
ENV_FILE  = $(abspath $(patsubst ~%,$(HOME)%,$(ENV)))
KUBECONFIG_ABS = $(abspath $(patsubst ~%,$(HOME)%,$(KUBECONFIG_FILE)))

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

.PHONY: check
check: lint test-queries sanity tofu-fmt tofu-validate tofu-test ## Run every offline check that runs no playbook (what CI runs)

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

.PHONY: tofu-test
tofu-test: ## tofu test with mocked providers, for each module or root that has tests/*.tftest.hcl (offline)
	@for d in $(sort $(dir $(patsubst %/tests/,%/,$(dir $(wildcard extensions/tofu/*/*/tests/*.tftest.hcl))))); do \
	  echo "== $$d"; \
	  $(TOFU) -chdir=$$d init -backend=false -input=false -no-color >/dev/null && \
	  $(TOFU) -chdir=$$d test -no-color || exit 1; \
	done

.PHONY: build
build: ## Build the collection tarball into build/
	ansible-galaxy collection build --force --output-path $(BUILD_DIR)

.PHONY: ee-build
ee-build: ## Build the execution environment, with the collection built from the tree
	rm -rf $(BUILD_DIR)/ee $(BUILD_DIR)/ee-context
	mkdir -p $(BUILD_DIR)/ee
	ansible-galaxy collection build --force --output-path $(BUILD_DIR)/ee
	mv $(BUILD_DIR)/ee/$(COLLECTION_NS)-$(COLLECTION_NAME)-*.tar.gz $(BUILD_DIR)/ee/$(COLLECTION_NS)-$(COLLECTION_NAME).tar.gz
	$(BUILDER) create -f execution-environment.yml -c $(BUILD_DIR)/ee-context -v 2
	@# A strict umask (077) would make the copied scripts unreadable by the image user (uid 1000).
	chmod -R a+rX $(BUILD_DIR)/ee-context
	@# The build downloads collections and packages: a name server that does not answer for a moment fails a step (seen twice on 2026-12-15, the
	@# host queries its name servers directly). Up to three tries, 30 seconds apart; a real error repeats and the third failure stops the build.
	@for try in 1 2 3; do \
	  $(ENGINE) build -f $(BUILD_DIR)/ee-context/Containerfile -t $(EE_LOCAL) \
	    $(if $(EE_REVISION),--label org.opencontainers.image.revision=$(EE_REVISION)) \
	    --label org.opencontainers.image.created=$(EE_CREATED) $(BUILD_DIR)/ee-context && exit 0; \
	  echo "ee-build: try $$try of 3 failed" >&2; [ $$try -lt 3 ] && sleep 30; \
	done; exit 1

.PHONY: ee-pull
ee-pull: ## Pull the published execution environment, pinned by digest (make run pulls it too when missing)
	$(ENGINE) pull $(EE_PUBLISHED)

.PHONY: ee-pin
ee-pin: ## Propose the digest of the published devel image as the pin of ansible-navigator.yml (prints the diff, never commits)
	sh ee/pin.sh $(PIN_ARGS)

.PHONY: ee-check
ee-check: ## Print the versions of the tools inside the execution environment (EE_IMAGE=$(EE_LOCAL) for a local build)
	$(ENGINE) run --rm $(EE_IMAGE) sh -c 'ansible --version | head -3; ansible-galaxy collection list 2>/dev/null | grep -E "startx|kubernetes"; \
	  tofu version | head -1; oc version --client | head -1; openshift-install version | head -1; helm version --short; aws --version; python3.14 --version'
	@# Offline proof that an AWS profile mounted as make run does is seen inside the EE (no network, no credential).
	@tmp=$$(mktemp -d) && mkdir "$$tmp/cache" && printf '[profile lsn-socle-fake]\nregion = eu-west-3\n' > "$$tmp/config" && chmod -R a+rX "$$tmp" && \
	  $(MAKE) --no-print-directory ee-aws-profile AWS_DIR="$$tmp" AWS_SSO_CACHE="$$tmp/cache"; rc=$$?; rm -f "$$tmp/config"; rmdir "$$tmp/cache" "$$tmp"; exit $$rc

.PHONY: ee-aws-profile
ee-aws-profile: # used by ee-check: the fake profile must be found by its file variable and under /root/.aws
	@$(NAVIGATOR) exec --eei $(EE_IMAGE) --lf $(NAVIGATOR_LOG) $(AWS_MOUNTS) -- \
	  'aws configure list --profile lsn-socle-fake | grep -q "eu-west-3" && \
	   test -d /root/.aws/sso/cache && test ! -e /root/.aws/credentials && test ! -e /root/.aws/config && \
	   echo "AWS profile mounts: ok (the lab config by AWS_CONFIG_FILE, the SSO cache at /root/.aws/sso/cache, nothing else of ~/.aws)"' \
	  || { echo "AWS profile mounts: the fake profile or the SSO cache is not seen inside the EE as expected" >&2; exit 1; }

.PHONY: run
run: ## A person runs a step: make run PLAYBOOK=<state_bucket|dns_zone|aws_ipi|tofu> ENV=<file> STEP=<step> [SHA=<sha256>]
	@if [ -z "$(PLAYBOOK)" ] || [ -z "$(ENV)" ] || [ -z "$(STEP)" ]; then \
	  echo "usage: make run PLAYBOOK=<playbook> ENV=<environment file> STEP=<step> [SHA=<plan sha256>] [EXTRA='-e k=v']" >&2; exit 2; fi
	@test -f "$(ENV_FILE)" || { echo "no environment file $(ENV_FILE)" >&2; exit 2; }
	@# The file is loaded as extra vars, which beat every fact a role sets: only socle_* (and the tofu_* and openshift_install_* options) may be keys.
	python3 scripts/refuse-env-keys.py "$(ENV_FILE)"
	@# EXTRA is given as extra vars too (-e): the same rule, and no template in a value. make exports it, so quoting cannot break the check.
	python3 scripts/refuse-env-keys.py --extra-env
	@# First line of ADR-0004: on the host, where the Git repositories are visible; the roles check again.
	sh roles/tofu/files/refuse-git-path.sh "$(OUTPUT_ROOT)"
	@test -f "$(AWS_DIR)/config" || { \
	  echo "No AWS config for the lab at $(AWS_DIR)/config. The execution environment sees only that directory, never the whole ~/.aws." >&2; \
	  echo "Create it with the profile of the lab only: see docs/user-guide/first-run-aws-ipi.md, 'The AWS profile of the lab'." >&2; exit 2; }
	@# Fail early on missing or expired AWS credentials (an SSO token cannot be refreshed through a
	@# read-only mount). A read-only call, on the host, skipped in check mode. Without AWS_PROFILE the
	@# default credentials would be used silently: say it, so the person sees which account runs.
	@if [ -z "$$AWS_PROFILE" ]; then \
	  echo "warning: AWS_PROFILE is not set: an AWS call of this step uses the [default] profile of $(AWS_DIR)/config." >&2; \
	elif ! printf '%s' "$(EXTRA)" | grep -q -- '--check'; then \
	  acct=$$(AWS_CONFIG_FILE="$(AWS_DIR)/config" AWS_SHARED_CREDENTIALS_FILE="$(AWS_DIR)/credentials" \
	    aws sts get-caller-identity --query Account --output text 2>/dev/null) || { \
	    echo "AWS profile '$$AWS_PROFILE' has no valid credentials in $(AWS_DIR)." >&2; \
	    echo "For an SSO profile, run first: AWS_CONFIG_FILE=$(AWS_DIR)/config aws sso login --profile $$AWS_PROFILE" >&2; exit 2; }; \
	  echo "AWS profile $$AWS_PROFILE, account $$acct"; fi
	mkdir -p "$(OUTPUT_ROOT)" "$(CACHE_ROOT)"
	$(NAVIGATOR_BASE) $(COLLECTION_NS).$(COLLECTION_NAME).$(PLAYBOOK) \
	  --eev "$(ENV_FILE):$(ENV_FILE):ro" \
	  --eev "$(OUTPUT_ROOT):$(OUTPUT_ROOT):rw" \
	  --eev "$(CACHE_ROOT):$(CACHE_ROOT):rw" \
	  $(if $(wildcard $(SECRETS_DIR)),--eev "$(SECRETS_DIR):$(SECRETS_DIR):ro") \
	  $(AWS_MOUNTS) \
	  $(if $(KUBECONFIG_FILE),--eev "$(KUBECONFIG_ABS):$(KUBECONFIG_ABS):ro" -e "socle_kubeconfig=$(KUBECONFIG_ABS)") \
	  --senv "LSN_SOCLE_HOME=$(HOME)" \
	  --senv "LSN_SOCLE_OUTPUT_ROOT=$(OUTPUT_ROOT)" \
	  -e "@$(ENV_FILE)" -e "socle_step=$(STEP)" \
	  $(if $(SHA),-e "tofu_apply_sha256=$(SHA)") $(EXTRA)

# The tests run the playbooks of tests/ in the image built from the tree (make ee-build first): the
# collection comes from that image; ansible-navigator mounts the working tree (with its .git, for the refusal tests).
.PHONY: test-tofu
test-tofu: ## Offline test of the role tofu in the EE (plan and apply of a root without provider or cloud)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/tofu/test.yml

.PHONY: test-openshift-install
test-openshift-install: ## Offline test of the role openshift_install in the EE (install-config, refusals, destroy with a fake installer)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/openshift_install/test.yml
	$(NAVIGATOR_TEST) tests/openshift_install/okd.yml
	$(NAVIGATOR_TEST) tests/openshift_install/log.yml

.PHONY: test-gitops
test-gitops: ## Offline test of the role gitops in the EE (render, env-file parsing, refusals; no cluster)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/gitops/test.yml

.PHONY: test-gitops-chart
test-gitops-chart: ## Render the two passes, the root and every child chart of the pinned cluster-argocd; check the Argo CD rights cover them (pulls public charts; no cluster)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/gitops/chart.yml

.PHONY: test-check
test-check: ## Offline test of the role check in the EE (the judgement of fake facts; no cluster)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/check/test.yml

.PHONY: test-lb
test-lb: ## Offline test of the role lb_test in the EE (the port 25 manifests and the refusals; no cluster)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/lb_test/test.yml

.PHONY: test-queries
test-queries: ## The describe queries of the role teardown_check on a sample of each answer (host Python: PyYAML and jmespath, requirements-dev.txt)
	python3 -I tests/teardown_check/test_queries.py

.PHONY: test-teardown
test-teardown: ## Offline test of the role teardown_check in the EE (the judgement of fake facts; no AWS call)
	mkdir -p "$(CACHE_ROOT)"
	$(NAVIGATOR_TEST) tests/teardown_check/test.yml

.PHONY: test
test: test-tofu test-openshift-install test-gitops test-check test-lb test-teardown ## Every offline role test, in the EE

.PHONY: clean
clean: ## Remove build/, .ansible/ and the .terraform folders of extensions/tofu
	rm -rf $(BUILD_DIR) .ansible
	find extensions -type d -name .terraform -prune -exec rm -rf {} + 2>/dev/null || true

include release.mk
