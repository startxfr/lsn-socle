# Host helper of the collection startx.lasuite_socle.
# - Offline checks (lint, sanity, tofu fmt and validate): they run no playbook and stay on the host (ADR-0006).
# - The execution environment (ee-build, ee-check) and every playbook run (run, test-*), through
#   ansible-navigator only (ADR-0006). Nothing here calls a cloud API, except `make run`, which a person runs.

# What a person types is made plain text first. A command-line variable is recursive: make would run a command substitution held in it every time it expands or
# exports it, whatever the recipe does (lsn-security, round 7, S-5; round 8, SF-4: TOFU='...' ran). `override X := $(value X)` keeps the text and expands nothing.
# Two loops: EVERY variable given on the command line becomes `override` plain text (the names that make itself uses, MAKE* and the special ones, are refused),
# and every variable of the environment becomes an ordinary plain variable (below). A default of this Makefile is not touched (the test is on the origin).
# Residual, stated in docs/environment-file.md: GNU make reads MAKEFLAGS and MAKEFILES of the environment at start-up; whoever sets the environment of the
# person already runs code as the person.
# The origins of the two names that choose the image of make run, read before the loops below change every origin (round 9, N3: read after them,
# EE_IMAGE of the command line was never seen). `override` here: a command-line ORIGIN_EE_IMAGE=command cannot replace them.
override ORIGIN_EE_IMAGE := $(origin EE_IMAGE)
override ORIGIN_EE_IMAGE_OVERRIDE := $(origin LSN_SOCLE_EE_IMAGE_OVERRIDE)
# Only a name of A-Za-z0-9_ is evaluated by the loops below (lsn-security, round 11, S2): `$(eval <name> := ...)` reads the name as make text, so a name of
# the environment such as `clean:BUILD_DIR` became a variable of the target clean, and a `$(...)` in a name ran. name_rest gives what is left of a name once
# those characters are removed; its helpers are `override` here and left out of the loops, so neither the environment nor the command line changes them.
override NAME_CHARS := a b c d e f g h i j k l m n o p q r s t u v w x y z A B C D E F G H I J K L M N O P Q R S T U V W X Y Z 0 1 2 3 4 5 6 7 8 9 _
override name_rest = $(eval override _name := $$(1))$(strip $(foreach c,$(NAME_CHARS),$(eval override _name := $$(subst $(c),,$$(_name)))))$(_name)
override NAME_HELPERS := NAME_CHARS name_rest _name NAME_HELPERS
# A typed name in MAKE% or .% is refused, not made plain: the loop below leaves those to make, and a typed MAKE_FOO='$(shell ...)' ran (round 10, C2).
# So are PATH and SHELL (round 11 on 4e51ca6, S1 and a nit): make runs its $(shell ...) calls, scripts/path-check.sh among them, with the PATH it started
# with, so a typed PATH (on the command line or through MAKEFLAGS) would reach the recipes without being judged; a typed SHELL would run every recipe.
# A typed name with another character than A-Za-z0-9_ is refused too.
$(foreach v,$(filter MAKE% .% PATH SHELL,$(.VARIABLES)),$(if $(filter command%,$(origin $(v))),$(error $(v) cannot be given on the command line of this Makefile)))
$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter command%,$(origin $(v))),$(if $(call name_rest,$(v)),$(error a name given on the command line holds a character other than A-Za-z0-9_))))
$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter command%,$(origin $(v))),$(eval override $(v) := $$(value $(v)))))
# Every variable of the environment keeps its text (lsn-security, round 11, S2: TOOLS_BIN='...' of the environment ran at parse time, even under make -n),
# as an ordinary variable of this Makefile, never `override` (round 11 on 31ef0b7, MUST-1: with override, the environment beat every later assignment of
# this Makefile, like make -e: an exported BUILD_DIR was what make clean removed, and a PLAIN_CHARS that adds characters turned the check of TOOLS_BIN off). So an assignment
# below with := wins over the environment, and ?= keeps the value of the environment. Only make -e keeps override, which is what it asks for. The names
# that make itself uses, MAKE% and .%, are left to it. The origins are compared whole (round 11 on 9e35fd2, MF3: `$(filter environment override,...)`
# matched the word `environment` alone): the first loop takes the origin `environment`, the second `environment override` (under make -e a variable of
# the environment reports `environment` until the first loop tries to assign it, then `environment override`). Then a last check stops make if a
# variable of the environment with a plain name still has an origin of the environment, either one, whatever the loops missed (a variable whose value make would expand). A name
# with another character is left as it is: make passes such a variable to the recipes as it came, and this Makefile never reads it (the functions that
# bash exports, `BASH_FUNC_<name>%%`, are such names).
$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter-out environment,$(origin $(v))),,$(if $(call name_rest,$(v)),,$(eval $(v) := $$(value $(v))))))
$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(and $(filter environment,$(firstword $(origin $(v)))),$(filter override,$(word 2,$(origin $(v))))),$(if $(call name_rest,$(v)),,$(eval override $(v) := $$(value $(v))))))
$(foreach v,$(filter-out MAKE% .% $(NAME_HELPERS),$(.VARIABLES)),$(if $(filter environment,$(firstword $(origin $(v)))),$(if $(call name_rest,$(v)),,$(error $(v) of the environment was not made plain))))

# The PATH of the caller holds no directory of lsn-socle, by its written path, by a link on its way or by its real path, no entry under /proc and no ~ or %:
# make runs sed, git and date below, and the recipes their tools, from that PATH, and a container of a run may have written such a directory (lsn-security,
# round 11, M1; on 31ef0b7, MUST-2 and SHOULD-1: the check here split the entries on spaces and judged the real path of their end only). Judged by
# scripts/path-check.sh, the rules of scripts/run-rules.sh, run by /bin/sh by absolute path before the first other program; anything but `ok` stops make
# (override: a PATH_CHECK=ok of the command line cannot replace the answer). The answer is compared whole, with the exit status of the helper
# (round 11 on 4e51ca6, nit: $(filter-out) let `ok ok` through). make itself was found on that PATH already. make runs only from the root of the
# tree (nit: `make -f <tree>/Makefile` from another directory ran the scripts/ of that directory; lastword: the files of MAKEFILES come first).
ifneq ($(abspath $(lastword $(MAKEFILE_LIST))),$(CURDIR)/Makefile)
$(error run make from the root of lsn-socle, where its Makefile is)
endif
override PATH_CHECK := $(shell /bin/sh scripts/path-check.sh path)
ifneq ($(.SHELLSTATUS)<$(PATH_CHECK)>,0<ok>)
$(error $(or $(PATH_CHECK),scripts/path-check.sh gave no answer))
endif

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
# The published image pinned by digest, read from ansible-navigator.yml (one place to change): what make run uses. Never from the command line or the
# environment (round 9, N3: EE_PUBLISHED=<other image> of the environment was run).
override EE_PUBLISHED := $(shell /usr/bin/sed -n 's/^ *image: *//p' ansible-navigator.yml)
EE_IMAGE        ?= $(EE_PUBLISHED)
# The image built from the tree by make ee-build: what the tests use (make run EE_IMAGE=$(EE_LOCAL) tries a change).
EE_LOCAL        ?= localhost/lsn-socle-ee:dev
# OCI labels of the image, set at build time (CI passes EE_REVISION=$GITHUB_SHA): the revision of the tree and the build date.
EE_REVISION     ?= $(shell git rev-parse HEAD 2>/dev/null)$(shell git diff --quiet HEAD 2>/dev/null || echo -dirty)
EE_CREATED      ?= $(shell date -u +%Y-%m-%dT%H:%M:%SZ)
# Host directories, mounted at the same absolute paths (printed paths stay valid on the host).
OUTPUT_ROOT     ?= $(HOME)/.local/share/lsn-socle
# the dedicated directories of the run, the only places make run accepts (round 10, A-F2): XDG_CACHE_HOME no longer moves the cache
CACHE_ROOT      ?= $(HOME)/.cache/lsn-socle
SECRETS_DIR     ?= $(HOME)/.config/lsn/secrets
# The AWS files the execution environment sees (ADR-0006, lsn-security E1): a directory made for the lab, with `config` and,
# only for a profile of static keys, `credentials`, plus the SSO token cache. Never the whole ~/.aws: its profiles may
# belong to other accounts. The cache holds the short-lived tokens of every SSO session of this workstation (the AWS
# CLI keeps it there whatever AWS_CONFIG_FILE says), the one trade-off left.
AWS_DIR         ?= $(HOME)/.config/lsn/aws
AWS_SSO_CACHE   ?= $(HOME)/.aws/sso/cache
# The other navigator runs (test-*, ee-check) go through scripts/navigator.sh: from an empty private directory, the tree mounted read-only, an empty
# environment and HOME, the log in ~/.local/state/lsn-socle (lsn-security, round 10, sixth pass: H1, M1, M2).
# The images reach scripts/navigator.sh through the environment, raw: the recipes name only the shell variable, so the shell never expands the value
# before the script judges it (lsn-security, round 10, L-i). EE_IMAGE not given is the pinned image.
override export NAV_EE_LOCAL := $(value EE_LOCAL)
override export NAV_EE_IMAGE := $(if $(filter undefined,$(ORIGIN_EE_IMAGE)),$(EE_PUBLISHED),$(value EE_IMAGE))
override NAVIGATOR_TEST   = NAV_IMAGE="$$NAV_EE_LOCAL" /bin/sh scripts/navigator.sh test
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

.DEFAULT_GOAL := help

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

.PHONY: check
check: lint test-queries test-make sanity tofu-fmt tofu-validate tofu-test ## Run every offline check that runs no playbook (what CI runs)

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
	/bin/sh ee/pin.sh $(PIN_ARGS)

.PHONY: ee-check
ee-check: ## Print the versions of the tools inside the execution environment (EE_IMAGE=$(EE_LOCAL) for a local build)
	@NAV_IMAGE="$$NAV_EE_IMAGE" /bin/sh scripts/navigator.sh versions
	@$(MAKE) --no-print-directory ee-aws-profile

.PHONY: ee-aws-profile
ee-aws-profile: # used by ee-check: offline proof that an AWS profile mounted as make run does is seen inside the EE, by its file variable and under /root/.aws
	@# scripts/navigator.sh makes the fake AWS directory itself: never AWS_DIR or AWS_SSO_CACHE, so no directory of yours is mounted (round 10, M2)
	@NAV_IMAGE="$$NAV_EE_IMAGE" /bin/sh scripts/navigator.sh aws-profile && \
	  echo "AWS profile mounts: ok (the lab config by AWS_CONFIG_FILE, the SSO cache at /root/.aws/sso/cache, nothing else of ~/.aws)" \
	  || { echo "AWS profile mounts: the fake profile or the SSO cache is not seen inside the EE as expected" >&2; exit 1; }

# What a person gives to make run is exported RAW, as RUN_* (the function value does not expand it: a `$(shell ...)` typed in a value stays text), and the
# names that make would export itself are not exported. scripts/make-run.sh judges each one and builds the command: no value of these variables is ever
# pasted into a recipe line (lsn-security, round 6, MF14). A static test of tests/gitops greps this recipe for that.
unexport PLAYBOOK ENV STEP SHA EXTRA KUBECONFIG_FILE EE_IMAGE
override export RUN_PLAYBOOK := $(value PLAYBOOK)
override export RUN_ENV := $(value ENV)
override export RUN_STEP := $(value STEP)
override export RUN_SHA := $(value SHA)
override export RUN_EXTRA := $(value EXTRA)
override export RUN_KUBECONFIG_FILE := $(value KUBECONFIG_FILE)
# The image: the pinned one, or the one the person typed on the command line, raw; the word that confirms another image: from the command line only. Both are
# ignored, with a warning, when they come from the environment (round 9, N3); make-run.sh refuses another image without the word.
override export RUN_EE_IMAGE := $(if $(filter command%,$(ORIGIN_EE_IMAGE)),$(value EE_IMAGE),$(EE_PUBLISHED))
override export RUN_EE_IMAGE_OVERRIDE := $(if $(filter command%,$(ORIGIN_EE_IMAGE_OVERRIDE)),$(value LSN_SOCLE_EE_IMAGE_OVERRIDE),)
$(if $(filter environment%,$(ORIGIN_EE_IMAGE)),$(warning EE_IMAGE of the environment is ignored by make run: give it on the command line, with LSN_SOCLE_EE_IMAGE_OVERRIDE=yes))
$(if $(filter environment%,$(ORIGIN_EE_IMAGE_OVERRIDE)),$(warning LSN_SOCLE_EE_IMAGE_OVERRIDE of the environment is ignored: give it on the command line))
export OUTPUT_ROOT CACHE_ROOT SECRETS_DIR AWS_DIR AWS_SSO_CACHE NAVIGATOR PYTHON

.PHONY: run
run: ## A person runs a step: make run PLAYBOOK=<state_bucket|dns_zone|aws_ipi|tofu> ENV=<file> STEP=<step> [SHA=<sha256>]
	@/bin/sh scripts/make-run.sh

.PHONY: run-image
run-image: ## Print what make run would give to scripts/make-run.sh, raw, as the Makefile sees it (not its /proc check), and run nothing
	@printf 'RUN_EE_IMAGE=%s\nRUN_EE_IMAGE_OVERRIDE=%s\n' "$$RUN_EE_IMAGE" "$$RUN_EE_IMAGE_OVERRIDE"
	@printf 'RUN_PLAYBOOK=%s\nRUN_ENV=%s\nRUN_STEP=%s\nRUN_SHA=%s\nRUN_EXTRA=%s\nRUN_KUBECONFIG_FILE=%s\n' "$$RUN_PLAYBOOK" "$$RUN_ENV" "$$RUN_STEP" \
	  "$$RUN_SHA" "$$RUN_EXTRA" "$$RUN_KUBECONFIG_FILE"

.PHONY: test-make
test-make: ## Host test of what make itself does with typed and inherited values (the image gate, plain text; needs make, runs no playbook)
	/bin/sh tests/make/test-make.sh

# The tests run the playbooks of tests/ in the image built from the tree (make ee-build first): the collection comes from that image; scripts/navigator.sh
# mounts the tree READ-ONLY at /lsn-socle-tree (with its .git, for the refusal tests), never read-write (round 10, H1).
.PHONY: test-tofu
test-tofu: ## Offline test of the role tofu in the EE (plan and apply of a root without provider or cloud)
	$(NAVIGATOR_TEST) tests/tofu/test.yml

.PHONY: test-openshift-install
test-openshift-install: ## Offline test of the role openshift_install in the EE (install-config, refusals, destroy with a fake installer)
	$(NAVIGATOR_TEST) tests/openshift_install/test.yml
	$(NAVIGATOR_TEST) tests/openshift_install/okd.yml
	$(NAVIGATOR_TEST) tests/openshift_install/log.yml

.PHONY: test-gitops
test-gitops: ## Offline test of the role gitops in the EE (render, env-file parsing, refusals, the root of chart suite; no cluster)
	$(NAVIGATOR_TEST) tests/gitops/test.yml
	$(NAVIGATOR_TEST) tests/gitops/suite.yml

.PHONY: test-gitops-chart
test-gitops-chart: ## Render the two passes (cluster-argocd), the root (suite) and every child chart; check the Argo CD rights cover them (pulls public charts; no cluster)
	$(NAVIGATOR_TEST) tests/gitops/chart.yml

.PHONY: test-check
test-check: ## Offline test of the role check in the EE (the judgement of fake facts; no cluster)
	$(NAVIGATOR_TEST) tests/check/test.yml

.PHONY: test-lb
test-lb: ## Offline test of the role lb_test in the EE (the port 25 manifests and the refusals; no cluster)
	$(NAVIGATOR_TEST) tests/lb_test/test.yml

.PHONY: test-queries
test-queries: ## The describe queries of the role teardown_check on a sample of each answer (host Python: PyYAML and jmespath, requirements-dev.txt)
	python3 -I tests/teardown_check/test_queries.py

.PHONY: test-teardown
test-teardown: ## Offline test of the role teardown_check in the EE (the judgement of fake facts; no AWS call)
	$(NAVIGATOR_TEST) tests/teardown_check/test.yml

.PHONY: test
test: test-tofu test-openshift-install test-gitops test-check test-lb test-teardown ## Every offline role test, in the EE

.PHONY: clean
clean: ## Remove build/, .ansible/ and the .terraform folders of extensions/tofu
	rm -rf $(BUILD_DIR) .ansible
	find extensions -type d -name .terraform -prune -exec rm -rf {} + 2>/dev/null || true

include release.mk
