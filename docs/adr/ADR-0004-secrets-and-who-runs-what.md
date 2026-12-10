# ADR-0004: Secrets stay local, and a person runs what touches a cloud

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-10, rules relayed by lsn-main)
- Related: [ADR-0002](ADR-0002-ansible-collection-layout.md), [ADR-0003](ADR-0003-opentofu-state-on-s3.md),
  [ADR-0006](ADR-0006-execution-environment-and-ansible-navigator.md),
  lsn-startx-context [ADR-0018](https://github.com/startxfr/lsn-startx-context/blob/main/docs/adr/ADR-0018-secret-scanning-pre-commit-hook.md)

## Context and problem

Provisioning a cluster needs cloud credentials, an OpenShift pull secret, an SSH key, and
produces a kubeconfig and an admin password. None of them may reach the repository, and the
team has no shared vault yet. Claude sessions write most of the code but must not hold
credentials or create cloud resources.

## Considered options

1. Local files and the usual environment variables, referenced by path.
2. Secrets encrypted with SOPS and committed.
3. An external vault (HashiCorp Vault, AWS Secrets Manager) from the start.

## Decision

Chosen option 1, because it matches the current team setup (no vault) and the standard tools.

- **Cloud credentials:** the standard mechanisms of each provider (`AWS_PROFILE` and
  `~/.aws/`, …). The collection never reads or writes them.
- **Pull secret, SSH key, other inputs:** files in `~/.config/lsn/secrets/` (directory 700,
  files 600). Environment files give their **paths**, never their values.
- **Outputs** (installer directory, kubeconfig, kubeadmin password): written outside every Git
  repository, by default `~/.local/share/lsn-socle/clusters/<cluster>/`. The roles refuse a
  path inside a Git repository.
- **Ansible:** `no_log: true` on every task that handles a secret value.
- **Repository:** a `.gitignore` safety net, and the secret-scanning pre-commit hook of
  lsn-startx-context ADR-0018. CI secrets live in the CI secret store when CI needs them.
- **Who runs what:**
  - anything that calls a cloud API (including `tofu plan`, `openshift-install`, the `aws` CLI) and
    any write to a cluster is run by a person;
  - Claude sessions write the code and run only offline checks (`tofu fmt`, `tofu validate`
    without a backend, `ansible-lint`, `ansible-test sanity`);
  - read-only checks on the STARTX lab follow the lab rules of lsn-startx-context;
  - every script has a safe `--help` and a `--dry-run`, and every playbook supports `--check`
    where the modules allow it;
  - since 2026-12-10 ([ADR-0006](ADR-0006-execution-environment-and-ansible-navigator.md)) the
    playbooks run only in the execution environment, through ansible-navigator (`make run`). The
    image never holds a secret: the inputs above are mounted read-only at run time, the outputs
    directory read-write, at the same paths as on the host. Claude sessions may build the image
    and run the offline role tests in it (`make ee-build`, `make test`).

## Consequences

- Good: no secret in Git, no new tool to adopt; the code works the same for a customer.
- Bad: each person keeps their own copy of the inputs; a vault becomes worth it when more
  people run the tools (decision to take then, in a new ADR).
- Bad: tests that need a cloud wait for a person to run them.
