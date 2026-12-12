# ADR-0006: An execution environment, and ansible-navigator to run every playbook

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-10, relayed by lsn-main)
- Related: [ADR-0002](ADR-0002-ansible-collection-layout.md), [ADR-0004](ADR-0004-secrets-and-who-runs-what.md),
  [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md)

## Context and problem

The collection needs ansible-core 2.22, hence Python 3.13 or later, plus OpenTofu, `oc`,
`openshift-install` and the AWS CLI at pinned versions. The STARTX workstation has Python 3.9 to 3.12
only, and every customer workstation differs. The first run of the state bucket stopped at
installing Python. The user wants every tool, library and collection in one image, and one way to
run the playbooks everywhere: on a workstation, in the Makefile and in CI.

## Considered options

1. A Python virtual environment on each host, plus the tools installed by hand.
2. An Ansible execution environment (EE) built with ansible-builder, and ansible-navigator as the
   only way to run the playbooks.
3. A plain container image run with `podman run`.

## Decision

Chosen option 2, because an EE is the standard Ansible packaging: the same image runs on any host
with podman, and ansible-navigator handles the mounts, the environment and the output.

- **Base image:** UBI 10 minimal, pinned by digest, with **Python 3.14** from the UBI AppStream.
  UBI 9 and UBI 10 have no Python 3.13; both have 3.14, which ansible-core 2.22 supports (3.13 to
  3.15). UBI was preferred to Fedora for its long life cycle and free redistribution.
- **Content** ([execution-environment.yml](../../execution-environment.yml)):
  - ansible-core 2.22 and ansible-runner;
  - `kubernetes.core` (pinned) with its Python dependencies;
  - the collection `startx.lasuite_socle` itself, from the tarball built from the tree;
  - OpenTofu 1.13.11, `oc` and `openshift-install` 4.22.24, helm 3.22.2 (for `kubernetes.core.helm`,
    [ADR-0007](ADR-0007-day-2-through-argo-cd-and-helm-repository.md)) and AWS CLI 2.35.6, installed by
    [ee/install-tools.sh](../../ee/install-tools.sh), each checked against a SHA-256 written in that
    script (the mirrors' checksum files for OpenTofu and OpenShift; for the AWS CLI, which publishes
    only a PGP signature, a SHA-256 computed when the version was chosen);
  - `git`, `jq`, `tar`, `unzip`.
  - Linux x86_64 only for now.
- **Never in the image:** a credential, a pull secret, a kubeconfig, an OpenTofu state. OpenTofu
  providers are not baked in either: `tofu init` downloads them as the committed lock files say.
- **ansible-navigator** ([ansible-navigator.yml](../../ansible-navigator.yml)): mode `stdout`, the EE
  image, pull policy `missing`, **playbook artifacts off** (they hold task results), the log in
  `~/.cache/lsn-socle/` (never in the repository), no SELinux relabelling of host files (`--security-opt=label=disable`:
  a deliberate trade-off, kept after the review of 2026-12-12. A `:z` relabel of the lab AWS directory alone would not
  be enough: the outputs, the cache, the secrets, the kubeconfig and the environment file are host directories of the
  user too, and relabelling them changes labels that other tools rely on. No other container option is set: the
  container is not privileged, and its inputs are read-only),
  `AWS_PROFILE` and `AWS_REGION` passed through.
- **`make run PLAYBOOK=... ENV=... STEP=... [SHA=...]`** is the entry point for a person. It mounts, at
  the same absolute paths so that printed paths stay valid on the host:
  - the environment file, read-only;
  - `~/.config/lsn/secrets/`, read-only, when it exists;
  - **the AWS files, by design a small set** (lsn-security E1, user decision 2026-12-12): `~/.config/lsn/aws/` (`config`
    and, for static keys, `credentials`, holding the lab profile only), read-only at its host path with
    `AWS_CONFIG_FILE` and `AWS_SHARED_CREDENTIALS_FILE` pointing to it, and `~/.aws/sso/cache/` at
    `/root/.aws/sso/cache` (`HOME` is `/root` in the container and the cache has no environment variable). Never
    the whole `~/.aws/`: every profile of the workstation, customer accounts included, would be readable by
    any playbook. **Trade-off left:** the cache holds the tokens of every SSO session of the workstation, and the AWS
    CLI keeps it there whatever `AWS_CONFIG_FILE` says. `make run` stops with instructions when the lab `config` is
    missing. `make ee-check` proves it with a fake profile, offline (the profile found, the cache present, no other
    file of `/root/.aws`). The override is `AWS_DIR=` and `AWS_SSO_CACHE=`. A read-only mount cannot refresh an
    SSO token: `make run` checks the profile on the host first (a read-only `sts
    get-caller-identity`, skipped with `--check`) and asks for `aws sso login --profile <p>`;
  - `~/.local/share/lsn-socle/` (outputs) and `~/.cache/lsn-socle/` (installer cache), read-write.

  It also passes the host home as `LSN_SOCLE_HOME`: the roles expand a leading `~` with it, so the
  `~` paths resolve to those mounts. (`HOME` itself cannot be set: the image entrypoint takes it
  from `/etc/passwd`, `/root` for the container user.)
- **Output directory, three lines of defence:**
  1. `make run` refuses an output root inside a Git repository, on the host where the repositories
     are visible (inside the container they are not);
  2. the roles refuse an output directory outside the mounted root (`LSN_SOCLE_OUTPUT_ROOT`), whose
     files would be lost with the container;
  3. the roles keep their own Git check.
- **Development loop:** a change in the tree reaches the EE by **a rebuild** (`make ee-build`); the
  tools sit in the base stage, so only the collection layers are rebuilt. The tests
  (`make test-tofu`, `make test-openshift-install`) run in the EE on the collection of the image,
  with the tree mounted read-only for their test roots.
- **Not through the EE:** `ansible-lint`, `ansible-test sanity`, `tofu fmt` and `tofu validate` run
  no playbook; they stay on the host and in the `Checks` workflow.
- **CI:** a workflow builds the EE on every push and runs the tests in it with ansible-navigator.
  From `devel` only, it publishes the image to `quay.io/startx_lsn/lsn-socle-ee`, with the
  repository variables `QUAY_USERNAME` and `QUAY_NAMESPACE` and the secret `QUAY_PASSWORD`; without
  the secret, the publish job is skipped.

## Consequences

- Good: one image, the same everywhere; the host needs only podman and ansible-navigator.
- Good: the versions of every tool are pinned and checked in one place.
- Bad: a change of a role needs an image rebuild before a run or a test.
- Bad: bigger downloads on the first build (about 1 GiB of tools and image).
- Follow-up: WP-0001 T2b builds it, before the first run by the user (T3).
- Done 2026-12-10: `ansible-navigator.yml` pins the published image by digest (`make run` and
  `make ee-pull` use it; the Makefile reads it from there); `make ee-build` builds
  `localhost/lsn-socle-ee:dev` from the tree, which the tests use and `make run EE_IMAGE=…` can try. The
  digest moves by a commit once CI has published the image of a reviewed change: `make ee-pin`
  (`ee/pin.sh`, `--dry-run` to only compare) reads the digest of `devel` on Quay anonymously, names its
  `devel-<sha12>` tag, rewrites the pin and prints the diff; it never commits.
- Changed 2026-12-12 (asked by lsn-security); first signed image: `sha256:4c6f2fbc73572d4411f39fad40d8c0a8b6ba5ed0b613d02dc097fc9d7fe21759` (`devel-0d0a248ef6e7`, run 48984208744, verified by lsn-security with cosign v3.1.6, Rekor entries 4371277556 and 4371277638). The image is signed. After CI publishes it, a separate job of `ee.yml`
  (the only one with `id-token: write`) signs the digest the build job reports with cosign keyless and attaches an
  SPDX SBOM attestation; cosign and syft are downloaded at a pinned version and checked against a SHA-256.
  `make ee-pin` refuses a digest that `cosign verify` and `cosign verify-attestation` do not accept with the
  identity `https://github.com/startxfr/lsn-socle/.github/workflows/ee.yml@refs/heads/devel` (cosign 3 or later on
  the workstation), and the release workflow checks the same on the pinned image before it re-tags it. Images built
  before that date are unsigned and cannot be pinned again. The labels `org.opencontainers.image.revision` and
  `created` are set at build time (`EE_REVISION`, `EE_CREATED` of the Makefile), no longer inherited from a base image.
- Retention, proposed (a Quay setting, the user's action): an auto-prune policy on
  `lsn-socle-ee` for the tags matching `^devel-[0-9a-f]{12}$`, keeping the 10 most recent (about 1.7 GB
  each); and a tag outside that pattern, for example `pin-<sha12>`, on the pinned manifest, so that
  the pruning never removes the image that `ansible-navigator.yml` pins.
