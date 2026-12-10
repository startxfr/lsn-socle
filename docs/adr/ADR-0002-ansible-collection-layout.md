# ADR-0002: The repository is the Ansible collection `startx.lasuite_socle`

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decisions of 2026-12-10)
- Related: [ADR-0003](ADR-0003-opentofu-state-on-s3.md), [ADR-0004](ADR-0004-secrets-and-who-runs-what.md),
  [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md)

## Context and problem

`lsn-socle` combines OpenTofu (cloud resources, managed clusters) and Ansible (OpenShift
installers, suite prerequisites) for many targets (lsn-startx-context ADR-0024). We need one
layout that keeps the prerequisites written once for every target, gives one entry point per
target, and can be installed and versioned as a whole.

## Considered options

1. Folders by layer at the repository root (`tofu/`, `ansible/`), glued by a Makefile.
2. One self-contained folder per target, each with its own OpenTofu and Ansible.
3. The repository is an Ansible collection that also ships the OpenTofu code and runs it.

## Decision

Chosen option 3: the repository root is the collection **`startx.lasuite_socle`**, because a
collection is versioned, installable (`ansible-galaxy collection install`), testable with
`ansible-test`, and its playbooks give one entry point per target.

```text
galaxy.yml, meta/runtime.yml      collection metadata
roles/
  tofu/                init, plan to a saved plan file, apply of that plan only, output
  openshift_install/   pinned openshift-install, install-config, IPI (later ABI, UPI)
  gitops/              day 2 on OpenShift: Argo CD, the Secrets it must not carry, the root
                       Application on helm-repository charts (ADR-0007; was `prerequisites`)
  check/               read-only checks of a cluster against lsn-operator's compatibility.md
playbooks/             one per target (aws_ipi.yml, then aws_rosa.yml, …) + prerequisites.yml, check.yml
extensions/tofu/
  modules/             reusable modules (state bucket, DNS, suite S3, …)
  targets/<target>/    one OpenTofu root per target (aws-ipi, aws-rosa, aws-eks, …)
examples/              non-secret variables files per target, *.example
docs/adr, docs/wp      decisions and work packages
Makefile               lint, sanity, tofu fmt/validate, and the documented run commands
```

- **OpenTofu is run by the `tofu` role**, which calls `tofu` directly (decided in WP-0001 T2,
  2026-12-10, rather than `community.general.terraform`): it keeps the text and the SHA-256 of the
  saved plan, and filters the sensitive outputs. `plan` and `apply` are separate steps: apply
  only takes the saved plan whose SHA-256 the person copies from the plan step.
- **Usage:** `make run PLAYBOOK=<target> ENV=<environment file> STEP=<step>`, which calls
  `ansible-navigator run startx.lasuite_socle.<target> -e @<environment>.yml -e socle_step=<step>` in the
  execution environment ([ADR-0006](ADR-0006-execution-environment-and-ansible-navigator.md): never
  `ansible-playbook` on the host), one step per run (for example `plan`, `apply`, `install`, `prerequisites`, `check`; each target
  lists its own). A variable, not tags: a run without `--tags` would run every step, apply
  included. The low-level playbook `tofu.yml` takes the role option `-e tofu_action=...` instead
  (changed 2026-12-10, WP-0001 T2). An environment file describes one cluster; it holds no secret
  ([ADR-0004](ADR-0004-secrets-and-who-runs-what.md)) and lives outside the collection.
- **Minimum versions:** ansible-core 2.22, OpenTofu 1.10 (S3 native locking,
  [ADR-0003](ADR-0003-opentofu-state-on-s3.md)). The ansible-core minimum was first 2.18 and
  was raised to 2.22 on 2026-12-10 (user decision), as 2.18 and 2.19 are past their end of life;
  2.22 needs Python 3.13 or later on the controller. Collection dependencies: `kubernetes.core`;
  others only when a role needs them. The modules aim to stay usable with
  Terraform, but only OpenTofu is tested.
- **Tests:** `ansible-lint`, `ansible-test sanity`, `tofu fmt -check` and `tofu validate` in CI
  and in `make check`, on the host; the offline role tests (`make test`) in the execution environment
  (ADR-0006); Molecule or a test cluster for the roles later, decided per WP.
- **Versioning:** SemVer in `galaxy.yml`, tags `vX.Y.Z` on `main`; publishing to Galaxy is a
  later decision.

## Consequences

- Good: one versioned artifact; the prerequisites role is shared by every target.
- Good: a customer installs the collection and keeps their environment files in their own repository.
- Bad: people who only want the OpenTofu modules find them under `extensions/tofu/`, a less
  usual place; the README says where.
- Bad: Ansible becomes a requirement even for a target that is OpenTofu only (EKS, ROSA).
- Follow-up: WP-0001 builds the skeleton, the `tofu` role and the first target.
