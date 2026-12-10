# Architecture overview

How `lsn-socle` is structured. This page ties the decisions together; each choice and its
alternatives are in the ADRs it links to.

- Written 2026-12-10. The design below is the target. **Today the skeleton and the role `tofu` exist**
  (WP-0001 T1 and T2): the collection metadata, the offline checks (`make check`), the CI, and a role that runs
  one OpenTofu step. Every other part is marked *planned* here, and in the diagram by a dashed border.
- Sources: [ADR-0002](adr/ADR-0002-ansible-collection-layout.md) (layout),
  [ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md) (state),
  [ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md) (secrets and who runs what),
  [ADR-0005](adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md) (the baseline that moves here).

## In one paragraph

A person describes one cluster in an **environment file**, which holds no secret and lives outside
the collection. A **playbook per target** reads it and runs four roles: `tofu` for the cloud
resources, `openshift_install` for the OpenShift installers, `prerequisites` for what the suite needs
on the cluster, and `check` to read the result against the requirements of `lsn-operator`. The
result is a cluster on which `lsn-operator` can deploy La Suite numérique. Whatever calls a cloud
API or writes to a cluster is run by a person, never by an automated session.

## The layers

```mermaid
flowchart TB
  subgraph person["The person who runs it (ADR-0004)"]
    ENV["Environment file<br/>one cluster, no secret,<br/>outside the collection"]
    SEC["Inputs in ~/.config/lsn/secrets/<br/>pull secret, SSH key: passed by path"]
    CRED["Cloud credentials<br/>AWS_PROFILE, ~/.aws"]
  end
  subgraph col["Collection startx.lasuite_socle"]
    PB["Playbook per target<br/>aws_ipi, then aws_rosa, ..."]
    TOFU["role tofu<br/>init, plan to a file,<br/>apply that file only, output"]
    MOD["extensions/tofu<br/>modules and one root per target"]
    INST["role openshift_install<br/>pinned installer, install-config,<br/>create and destroy"]
    PRE["role prerequisites<br/>cert-manager, CloudNativePG,<br/>Keycloak and OpenSearch operators,<br/>SCC, monitoring, StorageClass"]
    CHK["role check<br/>read only"]
  end
  STATE[("S3 bucket<br/>OpenTofu state, versioned,<br/>one per environment (ADR-0003)")]
  CLOUD["Cloud resources<br/>network, DNS, buckets,<br/>managed clusters"]
  CLUSTER["Cluster<br/>OpenShift, OKD or managed Kubernetes"]
  OUT["Outputs outside every Git repository<br/>~/.local/share/lsn-socle/clusters/{cluster}/<br/>kubeconfig, kubeadmin password"]
  COMPAT["lsn-operator compatibility.md"]
  OP["lsn-operator<br/>deploys La Suite numérique"]

  ENV --> PB
  SEC -.-> INST
  CRED -.-> TOFU
  PB --> TOFU --> MOD --> CLOUD
  TOFU <--> STATE
  PB --> INST --> CLUSTER
  INST --> OUT
  CLOUD --> CLUSTER
  PB --> PRE --> CLUSTER
  PB --> CHK --> CLUSTER
  CHK -. compared with .-> COMPAT
  CLUSTER --> OP

  classDef planned stroke-dasharray: 5 5
  class ENV,PB,MOD,INST,PRE,CHK,STATE,OUT planned
```

A solid border marks something that exists: the role `tofu`. The playbook `tofu` that runs it exists too, but
the playbook per target does not, so the box stays dashed. `extensions/tofu` has no code yet.

| Layer | What it holds | Status | Decided in |
|---|---|---|---|
| Environment file | The description of one cluster (target, region, sizes, versions, **paths** of the inputs). No secret. | the `socle_*` keys of the `tofu` role exist and are documented in [environment-file.md](environment-file.md); the AWS and installer keys are planned (T4) | ADR-0002, ADR-0004 |
| Playbook per target | One entry point per target, `aws_ipi` first; `prerequisites` and `check` playbooks for any cluster. | `playbooks/tofu.yml`, which runs one step of one root, **exists**; one playbook per target is planned, WP-0001 T4 | ADR-0002 |
| Role `tofu` | Copies `extensions/tofu` to `<output dir>/tofu/` and runs OpenTofu there, never in the collection: `init` with the backend settings from the environment file, `plan` to a saved file (with its text and SHA-256), `apply` of that saved plan only, `output`. It calls `tofu` directly. | **exists** (WP-0001 T2), tested offline on a null root | ADR-0002, ADR-0003 |
| `extensions/tofu` | The reusable modules (state bucket, DNS, suite S3) and one OpenTofu root per target. | **partly exists**: `modules/state_bucket` and `targets/state-bucket` are written (WP-0001 T3), **code done, not run yet**. The first cluster target is `aws-ipi` (T4). The offline test root `tests/tofu/targets/null` is not part of the design | ADR-0002, ADR-0003 |
| Role `openshift_install` | A pinned `openshift-install`, the `install-config.yaml`, IPI first, then ABI and UPI. | planned, WP-0001 T4 | ADR-0002 |
| Role `prerequisites` | The operators and settings that `lsn-operator` needs, on OpenShift first and written to be reused on Kubernetes. | planned, WP-0001 T5 | ADR-0002, ADR-0005 |
| Role `check` | Read-only checks of a cluster against the requirements of the `lsn-operator` compatibility matrix. | planned, WP-0001 T6 | ADR-0002, ADR-0005 |
| Skeleton, `make check`, CI | `galaxy.yml`, `meta/runtime.yml`, ansible-lint, `ansible-test sanity`, `tofu fmt` and `tofu validate` without a backend, the secret scan. | **exists** (WP-0001 T1) | ADR-0002, ADR-0004 |

## A run, in order

Steps 2 and 3 exist in the role `tofu`, tried on a null root only; the others are planned. The person runs
each step. The playbook `tofu` selects the step with `tofu_action` (`plan`, `apply`, `output`); the playbook
per target will select its steps too ([ADR-0002](adr/ADR-0002-ansible-collection-layout.md)).

1. **Bootstrap the state bucket**, once per environment (code done, not run yet): `bootstrap-plan`, then
   `bootstrap-apply`, then `migrate`, with `playbooks/state_bucket.yml`. The module creates the S3 bucket on
   a local state, then its own state moves into the bucket.
2. **Plan.** `tofu plan` writes a plan file, its text (`lsn-socle.tfplan.txt`) and its SHA-256. A person reads the text.
3. **Apply** that saved plan, and nothing else: the person gives its SHA-256 (`-e tofu_apply_sha256=...`) and the
   role refuses any other plan.
4. **Install the cluster** with `openshift-install` (or leave a managed cluster to OpenTofu). The
   installer directory, the kubeconfig and the `kubeadmin` password are written outside every Git
   repository.
5. **Install the prerequisites** on the cluster.
6. **Check**, read only: the cluster meets what `lsn-operator` needs.
7. **Hand over** to `lsn-operator`: install it through OLM and create a `Suite` (not part of this
   repository).
8. **Tear down**, when the cluster was a throwaway: `openshift-install destroy`, then `tofu destroy`.

## Where things live

| What | Where | Rule |
|---|---|---|
| Environment file | outside the collection, in the repository of the person or the customer | holds paths, never values |
| Pull secret, SSH key | `~/.config/lsn/secrets/` (directory mode 700, files 600) | passed by path |
| Cloud credentials | the usual mechanism of the provider | the collection never reads or writes them |
| Installer directory, kubeconfig, `kubeadmin` password | `~/.local/share/lsn-socle/clusters/<cluster>/` by default | the roles refuse a path inside a Git repository |
| Local state of the bootstrap | `~/.local/share/lsn-socle/environments/<environment>/` by default | until it moves into the bucket; refused inside a Git repository |
| OpenTofu work directory | `<output dir>/tofu/`, a copy of `extensions/tofu` made by the role | the code never runs inside the collection; the output directory is refused inside a Git repository |
| OpenTofu state | one S3 bucket per environment, key `<cluster>/<target>.tfstate` | versioned, encrypted, locked with the native lock file; access limited to the people who run the tools |
| Secret values in a task | Ansible `no_log: true` | on every task that handles one |

## What stays outside

- **The suite itself.** `lsn-operator` deploys La Suite numérique; `lsn-socle` stops at a cluster that meets its
  [compatibility matrix](https://github.com/startxfr/lsn-operator/blob/main/docs/compatibility.md).
- **The lab and the operator gates.** The hand-built OpenShift baseline moves here block by block (ADR-0005); the
  lab environments and the gates of `lsn-operator` stay in
  [lsn-startx-context](https://github.com/startxfr/lsn-startx-context/tree/main/environments/openshift).
- **Anything that calls a cloud.** Sessions of Claude write the code and run offline checks only.
