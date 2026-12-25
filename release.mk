# Releases of the collection (ADR-0008, docs/releasing.md). Included by the Makefile.

##@ Release

# The version of the release is the one of galaxy.yml; the tag is v$(VERSION).
VERSION          := $(shell /usr/bin/sed -n 's/^version: *//p' galaxy.yml)
# The tools of a release live outside every directory that make run mounts into the container (round 10, A-F1: under the output root, a role or an
# image could replace git-cliff, which then ran on the host in the signing clone). The archive is checked against its SHA-512 before every use.
TOOLS_BIN        ?= $(HOME)/.local/share/lsn-socle-tools/bin
# a plain absolute path: what is left of it once the allowed characters are taken out must be empty (round 11, S2). A value of the environment or of the
# command line is already plain text (the loops of the Makefile), so expanding it gives its text; the default expands HOME, itself plain. The helpers are
# override: neither the environment nor the command line can replace them (round 11 on 31ef0b7, MUST-1: a PLAIN_CHARS that adds characters, plain_rest= or _plain= of the
# environment turned the check off). What is left is compared between two marks, never stripped (SHOULD-5: $(strip) and $(words) did not see a space or a
# line break at either end; a leading blank of a value typed on the command line is stripped by make itself, so that end comes from the environment;
# and GIT_CLIFF_KEPT was then split). Then TOOLS_BIN is not in a directory of lsn-socle, by any hop (scripts/path-check.sh, nit).
override PLAIN_CHARS := a b c d e f g h i j k l m n o p q r s t u v w x y z A B C D E F G H I J K L M N O P Q R S T U V W X Y Z 0 1 2 3 4 5 6 7 8 9 . _ / -
override plain_rest = $(eval override _plain := $$($(1)))$(strip $(foreach c,$(PLAIN_CHARS),$(eval override _plain := $$(subst $(c),,$$(_plain)))))$(_plain)
ifneq (<$(call plain_rest,TOOLS_BIN)>,<>)
$(error TOOLS_BIN must be a plain absolute path (A-Za-z0-9._/-))
endif
$(if $(filter /%,$(TOOLS_BIN)),,$(error TOOLS_BIN must be a plain absolute path (A-Za-z0-9._/-)))
override TOOLS_CHECK := $(shell /bin/sh scripts/path-check.sh tools '$(TOOLS_BIN)')
ifneq ($(.SHELLSTATUS)<$(TOOLS_CHECK)>,0<ok>)
$(error $(or $(TOOLS_CHECK),scripts/path-check.sh gave no answer))
endif
# The pin cannot be replaced from the environment or the command line (lsn-security, L-j): override and :=.
override GIT_CLIFF_VERSION := 2.14.2
override GIT_CLIFF_KEPT    = $(TOOLS_BIN)/$(GIT_CLIFF_ARCHIVE)
override GIT_CLIFF_ARCHIVE = git-cliff-$(GIT_CLIFF_VERSION)-x86_64-unknown-linux-gnu.tar.gz
# SHA-512 of that archive for 2.14.2, kept here: a checksum file downloaded from the same release protects the transport only.
# Taken from the .sha512 file of the release on 2026-12-12; change both lines together.
override GIT_CLIFF_SHA512 := 26d1f7c8ea2400f2ccb0b2e7f321635f600b583bf4cd1f7afaa5e8c24068ad1088a2504e0a4d9f4333d4bb20a80329327d9462634343ee3af91e1a7fbdc6f18a
override COLLECTION_TARBALL = $(BUILD_DIR)/startx-lasuite_socle-$(VERSION).tar.gz

.PHONY: git-cliff
git-cliff: $(GIT_CLIFF_KEPT) ## Download git-cliff (linux x86_64) outside the repository and every mounted directory, checking its pinned SHA-512
$(GIT_CLIFF_KEPT):
	mkdir -p -m 700 "$(TOOLS_BIN)"
	cd "$(TOOLS_BIN)" && curl -sSfLO https://github.com/orhun/git-cliff/releases/download/v$(GIT_CLIFF_VERSION)/$(GIT_CLIFF_ARCHIVE)
	cd "$(TOOLS_BIN)" && echo '$(GIT_CLIFF_SHA512)  $(GIT_CLIFF_ARCHIVE)' | sha512sum -c - || { rm -f $(GIT_CLIFF_KEPT); exit 1; }

# changelog adds the section of v$(VERSION) on top of CHANGELOG.md and never rewrites a released
# section. Release candidates are folded into the final (ignore_tags in cliff.toml), so the sections
# of the earlier release candidates of that version are removed. The range starts at the last tag that
# is not a release candidate, or at the first commit for the first release. Write the opening note of
# the section by hand after this target.
CHANGELOG_BASE = $(firstword $(subst -, ,$(VERSION)))
CHANGELOG_FROM = $(shell git describe --tags --abbrev=0 --exclude '*-rc.*' 2>/dev/null)
.PHONY: changelog
changelog: git-cliff ## Add the section of v<version of galaxy.yml> to CHANGELOG.md (release-prep commit)
	@! grep -q '^## \[$(VERSION)\]' CHANGELOG.md || { echo "CHANGELOG.md already has a section $(VERSION)"; exit 1; }
	@# checked before every use, then run from a private directory of this run only (no check-then-run on a shared file)
	@# never under TMPDIR (round 11, S1: a TMPDIR in a mounted root let a container swap git-cliff between the check and the run)
	@set -e; d=$$(env -u TMPDIR mktemp -d); trap 'rm -rf "$$d"' EXIT; \
	  cp $(GIT_CLIFF_KEPT) "$$d/a.tar.gz"; \
	  echo '$(GIT_CLIFF_SHA512)  '"$$d/a.tar.gz" | sha512sum -c - >/dev/null || { echo "refused: $(GIT_CLIFF_KEPT) does not match its SHA-512" >&2; exit 1; }; \
	  tar -xzOf "$$d/a.tar.gz" git-cliff-$(GIT_CLIFF_VERSION)/git-cliff > "$$d/git-cliff"; chmod 700 "$$d/git-cliff"; \
	  "$$d/git-cliff" $(if $(CHANGELOG_FROM),$(CHANGELOG_FROM)..HEAD) --tag v$(VERSION) --prepend CHANGELOG.md
	awk -v rc='## [$(CHANGELOG_BASE)-rc.' -v keep='## [$(VERSION)]' \
		'/^## \[/ { skip = index($$0, rc) == 1 && index($$0, keep) != 1 } !skip' CHANGELOG.md > CHANGELOG.md.tmp
	mv CHANGELOG.md.tmp CHANGELOG.md

# release-check is what the release workflow checks before it publishes anything, run on the commit to
# tag: the CHANGELOG section, and an image pinned in ansible-navigator.yml whose collection is exactly the
# one of this tree (the shipped bits are the tested bits: nothing is rebuilt). The collection is built from
# the tree inside that image, and the checksums of its FILES.json are compared with those of the
# collection installed in the image. Read-only; pulls the image.
.PHONY: release-check
release-check: ## Check that HEAD can be tagged v<version>: CHANGELOG section, pinned image holding this tree's collection
	@grep -q '^## \[$(VERSION)\]' CHANGELOG.md || { echo "CHANGELOG.md has no section $(VERSION): make changelog" >&2; exit 1; }
	@case "$(EE_PUBLISHED)" in *@sha256:*) ;; *) echo "ansible-navigator.yml does not pin an image by digest" >&2; exit 1 ;; esac
	$(ENGINE) pull -q $(EE_PUBLISHED) >/dev/null
	$(ENGINE) run --rm --user 0 -v "$(CURDIR):/src:ro,Z" --entrypoint sh $(EE_PUBLISHED) /src/ee/release-check.sh $(VERSION)

.PHONY: collection-build
collection-build: ## Build the collection tarball in build/ with the tools of the pinned image (what a release attaches)
	@# Built inside the pinned execution environment, not with a pip install on the runner (lsn-security N1): the tools that
	@# build the released file are the tools that were tested. release-check compares its content with the image's collection.
	@case "$(EE_PUBLISHED)" in *@sha256:*) ;; *) echo "ansible-navigator.yml does not pin an image by digest" >&2; exit 1 ;; esac
	mkdir -p $(BUILD_DIR)
	$(ENGINE) run --rm --user 0 -v "$(CURDIR):/src:ro,Z" -v "$(abspath $(BUILD_DIR)):/out:Z" --entrypoint ansible-galaxy \
	  $(EE_PUBLISHED) collection build --force --output-path /out /src
	@test -f $(COLLECTION_TARBALL) && echo "built: $(COLLECTION_TARBALL)"
