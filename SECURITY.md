# Security policy

`lsn-socle` builds clusters. It handles, or sits next to, cloud credentials, OpenShift pull secrets,
SSH keys, kubeconfigs and `kubeadmin` passwords, and the OpenTofu state of a cluster. A flaw here can
expose an account or a cluster, so please report it privately.

## Report a vulnerability

- Use **GitHub private vulnerability reporting**: on
  [`startxfr/lsn-socle`](https://github.com/startxfr/lsn-socle), open the **Security** tab and choose
  **Report a vulnerability**. Only the maintainers see the report.
- If that button is not there, open a public issue that says only that you have a security report and
  asks for a private contact. **Do not write the details in the issue.**
- Say which version or commit you tested, what you did, what happened and what you expected. Add the
  smallest example that shows it.
- **Never put a real credential, pull secret, kubeconfig or token in a report.** Use a placeholder.

We acknowledge a report, keep you informed while we work on it, and credit you in the fix if you wish.

## What is in scope

- The code of the collection: roles, playbooks, OpenTofu modules and scripts, in particular what
  they do with secrets and where they write:
  - a secret printed in a log, a plan, a state or a task result (a task without `no_log`);
  - a secret, a kubeconfig or an installer directory written inside a Git repository, or with
    permissions that are too open;
  - a role that applies a plan the person did not read, or acts on a cluster or an account other than
    the one in the environment file;
  - an input (an environment file, a variable) that reaches a shell command or a template without
    being quoted.
- The repository itself: the CI workflows and the actions and tools they download, the `.gitignore` and
  `.gitleaks.toml` safety nets, the examples.

## What is out of scope

A flaw in OpenShift, OKD, Kubernetes, a cloud provider, OpenTofu, Ansible or another dependency
belongs to that project: report it there. If our code makes such a flaw worse, report that part here.

## Supported versions

Before `1.0`, only the latest release and the `devel` branch receive fixes.

## If you committed a secret by mistake

Treat it as leaked: **revoke or rotate it first**, then tell the maintainers so that the history can be
cleaned. Removing it in a later commit does not remove it from the history.
The rules that keep secrets out of the repository are in
[ADR-0004](docs/adr/ADR-0004-secrets-and-who-runs-what.md); the CI runs a secret scan on every push.
