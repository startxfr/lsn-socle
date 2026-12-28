# lsn-socle

The infrastructure layer of [La Suite numérique](https://lasuite.numerique.gouv.fr) by STARTX.
`lsn-socle` provisions an OpenShift or Kubernetes cluster, with everything the suite needs
installed on it, so that [`lsn-operator`](https://github.com/startxfr/lsn-operator) can deploy
La Suite numérique (Docs, Drive, Messages, …) right away. *Socle* is French for "base".

> **Status: code written, never run.** The repository was created on 2026-12-10. The first target,
> **OpenShift on AWS (IPI)**, exists as code: the state bucket, the DNS zone, the suite S3 buckets, the
> installer role, and the execution environment that runs them. One target has run end to end, the compact cluster on AWS
> (2026-12-13, [report](docs/reports/2026-12-13-compact-run-c3.md)); everything changed since is tested **offline only**
> ([compatibility](docs/compatibility.md)). The day-2 role (Argo CD and the helm-repository charts) is written against the
> published `cluster-argocd` (the two passes) and `suite` (the La Suite root). The read-only `check` role, OKD, the compact shape and the port 25 test through the load balancer
> are written too. To run it, follow the
> [first run](docs/user-guide/first-run-aws-ipi.md). The work is
> [WP-0001](docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md); see the [Roadmap](#roadmap).

This is a community project under the [MIT licence](LICENSE), built by STARTX on La Suite
numérique. It is not an official DINUM or ANCT project.

## What it does

`lsn-socle` takes you from a cloud account, or from machines in your data centre, to a cluster
that is ready for `lsn-operator`:

1. **The cluster.** Through the managed service of a cloud provider, on bare metal instances of a
   cloud, or on premises with the OpenShift installers.
2. **The suite prerequisites**, installed and checked on that cluster:
   - cert-manager, for the certificates of the apps and of the identity provider;
   - CloudNativePG, for the PostgreSQL databases;
   - the OpenSearch operator, for the search of Messages (on OpenShift, with its dedicated SCC);
   - a Keycloak operator (Red Hat build of Keycloak on OpenShift, or the community operator);
   - a default StorageClass, an ingress or the OpenShift router, and DNS for the suite domain;
   - on request, the S3 buckets and access keys of the suite.

Deploying La Suite numérique itself is the job of `lsn-operator`. `lsn-socle` stops at a cluster
on which the operator's prerequisites are met (see its
[compatibility matrix](https://github.com/startxfr/lsn-operator/blob/main/docs/compatibility.md)).

## Targets

| Where | OpenShift | Kubernetes |
|---|---|---|
| AWS | ROSA (managed); OpenShift on EC2 or bare metal instances (IPI) | EKS |
| Azure | ARO (managed); OpenShift on bare metal or VM instances | AKS |
| Google Cloud | OpenShift on bare metal or VM instances | GKE |
| Scaleway | OpenShift on Elastic Metal (bare metal) | Kapsule |
| OVHcloud | OpenShift on bare metal | Managed Kubernetes |
| Hetzner | OpenShift on dedicated servers | only if a managed offer exists (to check) |
| On premises | Agent-based Installer (ABI), IPI on bare metal, UPI when needed; OKD as the community alternative | **not supported** |

**Kubernetes only as a managed service.** On premises, and on raw cloud instances, `lsn-socle`
installs OpenShift (or OKD), never a self-managed Kubernetes distribution. Kubernetes is supported
when a cloud provider runs it for you.

Cluster shapes, from the smallest: single node (SNO), compact (3 nodes, control plane and workers
together), and standard (3 control plane nodes and separate workers).

## How

- **[OpenTofu](https://opentofu.org)** describes the cloud resources and the managed clusters
  (networks, DNS zones, instances, ROSA, EKS, AKS, GKE, Kapsule, …). OpenTofu is the open source
  fork of Terraform; the modules aim to stay usable with Terraform too.
- **[Ansible](https://www.ansible.com)** drives the OpenShift installers (`openshift-install` for
  IPI and the Agent-based Installer, UPI steps), then bootstraps Argo CD, which installs the suite
  prerequisites from the charts of the [STARTX helm-repository](https://github.com/startxfr/helm-repository)
  ([ADR-0007](docs/adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)), and checks the result.
  The Argo CD path is for OpenShift and OKD.
- **One entry point per target**, so that a cluster is a reviewed, repeatable step: describe the
  target in a variables file, plan, apply, check.
- **No secret in the repository.** Cloud credentials, pull secrets and kubeconfigs stay on the
  machine of the person who runs the tools, or in the secret store of the CI.

Layout: the repository is the Ansible collection **`startx.lasuite_socle`**
([ADR-0002](docs/adr/ADR-0002-ansible-collection-layout.md)): the roles `tofu` and `openshift_install`
(`gitops` for day 2 on OpenShift; `check` is planned), the playbooks `state_bucket`, `dns_zone`, `aws_ipi` and `gitops`, and the OpenTofu
code under `extensions/tofu/`. It needs ansible-core 2.22+ and OpenTofu 1.10+, which the **execution environment**
([ADR-0006](docs/adr/ADR-0006-execution-environment-and-ansible-navigator.md)) brings in one image: a workstation needs only
podman, ansible-navigator and ansible-builder. The OpenTofu state lives in one
S3 bucket per environment ([ADR-0003](docs/adr/ADR-0003-opentofu-state-on-s3.md)); secrets stay in
local files and are passed by path ([ADR-0004](docs/adr/ADR-0004-secrets-and-who-runs-what.md)).
All decisions: [docs/adr](docs/adr/README.md); planned work: [docs/wp](docs/wp/README.md).

## Quick start

For OpenShift on AWS. **Nothing here has been run against AWS yet**; a person runs each step that calls the cloud,
and reads every plan before it is applied.

1. **Prepare the inputs, outside the repository:** an AWS account and a **profile** of the lab in `~/.config/lsn/aws/` (select it with `AWS_PROFILE`; for
   an SSO profile run `aws sso login --profile <profile>` first), a Red Hat pull secret and an SSH public key in
   `~/.config/lsn/secrets/`.
2. **Get the execution environment:** `make ee-pull` fetches the published image, pinned by digest (`make run` also pulls
   it when it is missing). `make ee-build` builds one from your tree instead, for a change that is not published yet.
3. **Write an environment file** from [examples/environment.yml.example](examples/environment.yml.example), outside the
   repository. Every key is in [docs/environment-file.md](docs/environment-file.md); it holds paths, never a secret.
4. **Run the steps**, one at a time, with `make run PLAYBOOK=<playbook> ENV=<file> STEP=<step>`:

   ```sh
   make run PLAYBOOK=state_bucket ENV=lab.yml STEP=bootstrap-plan   # once per environment: the state bucket
   make run PLAYBOOK=dns_zone     ENV=lab.yml STEP=plan              # once per environment: the DNS zone
   make run PLAYBOOK=aws_ipi      ENV=lab.yml STEP=plan              # then apply, install-config, install
   ```

   `apply` takes only the plan that you read: `SHA=<the sha256 printed by the plan>`. The steps and their order are in
   [docs/environment-file.md](docs/environment-file.md#the-steps). The cluster, its kubeconfig and its `kubeadmin` password
   end up in `~/.local/share/lsn-socle/clusters/<cluster>/`.
5. **Day 2:** `STEP=gitops-render` writes the Argo CD manifests for you to read, then `STEP=gitops` installs Argo CD and the
   root `Application` ([role](roles/gitops/README.md)), from the published `cluster-argocd` 21.3.513 and `suite` 21.3.509.
6. **Tear down** a throwaway cluster with `destroy-cluster`, then `destroy-plan` and `destroy-apply`.

## Roadmap

AWS first, because the STARTX lab runs there:

1. **OpenShift on AWS (IPI)**, the single node of the lab, then **ROSA**.
2. **OKD single node on AWS** and a **compact 3-node OpenShift cluster**, needed by `lsn-operator`
   `v0.12` (March 2027).
3. **EKS**, the first managed Kubernetes.
4. The other clouds (Azure, Google Cloud, Scaleway, OVHcloud, Hetzner) and the on-premises
   installers (ABI, IPI on bare metal, UPI).

The suite prerequisites are written once and work on every target, starting with OpenShift.

## Related projects

| Repository | Role |
|---|---|
| [`lsn-operator`](https://github.com/startxfr/lsn-operator) | The Kubernetes operator that deploys La Suite numérique on the cluster |
| [`lsn-startx-context`](https://github.com/startxfr/lsn-startx-context) | Coordination of the STARTX work on La Suite numérique: rules, roadmap, decisions ([ADR-0024](https://github.com/startxfr/lsn-startx-context/blob/main/docs/adr/ADR-0024-lsn-socle.md) records this project) |
| [`suitenumerique`](https://github.com/suitenumerique) | The upstream projects of La Suite numérique |

## Documentation

| Page | What it says |
|---|---|
| [docs/user-guide/first-run-aws-ipi.md](docs/user-guide/first-run-aws-ipi.md) | First run, step by step: the environment, then one OpenShift single node on AWS, from the plan to the teardown and the cost |
| [docs/user-guide/troubleshooting.md](docs/user-guide/troubleshooting.md) | What to do when a step stops: the messages of each step, the cause, the fix |
| [docs/architecture.md](docs/architecture.md) | How the parts fit: environment file, playbooks, roles, execution environment, state, outputs |
| [docs/environment-file.md](docs/environment-file.md) | Every key of the environment file, and the steps of each playbook |
| [docs/compatibility.md](docs/compatibility.md) | Targets, versions and status of each (none run yet) |
| [docs/glossary.md](docs/glossary.md) | The terms used here (SNO, IPI, ABI, SCC, CNPG, …) |
| [docs/adr](docs/adr/README.md), [docs/wp](docs/wp/README.md) | Decisions and planned work |
| [docs/reports](docs/reports/) | Reports of the work and of the real runs, for the team |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md): `devel` branch, `make check` and `make test` (offline, the same as
CI), signed Conventional Commits, no secret in the repository. Report a security flaw as
[SECURITY.md](SECURITY.md) says, never in a public issue.

## Licence

[MIT](LICENSE), © 2026 STARTX.
