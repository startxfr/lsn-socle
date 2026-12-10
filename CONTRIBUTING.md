# Contributing to lsn-socle

Thank you for helping. `lsn-socle` is a community project under the [MIT licence](LICENSE), built by
STARTX. By contributing, you agree that your contribution is licensed under the MIT licence.
Report a security flaw through [SECURITY.md](SECURITY.md), not in a public issue.

## Before you start

- **A decision** (a layout, a tool, a target, a rule) is an ADR in `docs/adr/`: copy
  [the template](docs/adr/template.md), take the next number, add it to
  [the index](docs/adr/README.md). Read [ADR-0002 to ADR-0005](docs/adr/README.md) before writing code.
- **Planned work** is a WP in `docs/wp/`, from [its template](docs/wp/template.md), added to
  [the index](docs/wp/README.md). For a change of some size, open an issue or a WP first, so that we
  agree on the shape before you write it.
- [docs/architecture.md](docs/architecture.md) shows how the parts fit. What does not exist yet is marked
  *planned* there and in the README.

## Set up

- Python 3.13 or later and **ansible-core 2.22 or later**, `pip install -r requirements-dev.txt` for
  ansible-lint, and **OpenTofu 1.10 or later**.
- Podman or Docker for `ansible-test sanity` (the Makefile uses `--docker`, which works with Podman).
- [gitleaks](https://github.com/gitleaks/gitleaks), to scan before you push: `gitleaks git --config .gitleaks.toml`.

## Check your change

```sh
make help     # the targets
make check    # ansible-lint, ansible-test sanity, tofu fmt and validate: what the CI runs
```

Every check is **offline**: none calls a cloud, a state backend or a cluster. Run `make check` before
you open a pull request; the `Checks` workflow runs the same commands.

## The rules that matter most

These come from [ADR-0004](docs/adr/ADR-0004-secrets-and-who-runs-what.md).

- **No secret in the repository**: no credential, pull secret, SSH key, kubeconfig, state file or
  `kubeadmin` password, not even in an example. Inputs are files outside the repository, passed **by
  path**. Examples hold placeholders and end in `.example`.
- **A person runs what touches a cloud.** Do not add a test, a CI job or a default that calls a cloud API
  or creates a resource without a person starting it. `tofu apply` takes only a plan that was saved and read.
- **Every script has a safe `--help` and a `--dry-run`**, and every playbook works with `--check` where
  its modules allow. A task that handles a secret value has `no_log: true`.
- **Outputs go outside every Git repository.** A role refuses an output path inside one.
- Keep the OpenTofu modules usable with Terraform where it costs nothing; only OpenTofu is tested.

## Branches and commits

- The work happens on **`devel`**; **`main`** receives the reviewed releases. Open a pull request towards
  `devel`, with one topic each.
- **Conventional Commits**, in English: `feat(aws): ...`, `fix(prerequisites): ...`,
  `docs(adr): ...`, `ci: ...`. Sign your commits (`git commit -S`). No `Signed-off-by` line is required.
- Do not rewrite shared history. Do not bypass a hook (`--no-verify`).

## Documentation

- English, short sentences, one idea per paragraph. Name a file, a command or a version rather than
  saying "the usual".
- Say what **exists** and what is **planned**. A page must never describe a role that is not written as
  if it ran.
- Update the [README](README.md), the CHANGELOG and the page that your change makes false.

## For the STARTX team and the Claude sessions

The workflow with the `lsn-*` scripts (`lsn-push.sh socle --local`, review by lsn-main, then push and
promote) is in [CLAUDE.md](CLAUDE.md) and in the workspace rules of
[lsn-startx-context](https://github.com/startxfr/lsn-startx-context). Stage only your own files: several
sessions share a checkout.
