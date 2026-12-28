# Architecture overview

How `lsn-socle` is structured. This page ties the decisions together; each choice and its
alternatives are in the ADRs it links to.

- Written 2026-12-10. The design below is the target. **Today the code of WP-0001 T1 to T6, of the OKD and compact
  work of WP-0002, and of the execution environment exists**: the skeleton and the CI, the roles `tofu`,
  `openshift_install`, `gitops`, `check` and `lb_test`, the playbooks `state_bucket`, `dns_zone`, `aws_ipi`, `gitops`
  and `check`, the OpenTofu roots, and the execution environment. It is tested offline and **has not been run against a
  cloud yet**: to run it, follow the [first run](user-guide/first-run-aws-ipi.md).
- Sources: [ADR-0002](adr/ADR-0002-ansible-collection-layout.md) (layout),
  [ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md) (state),
  [ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md) (secrets and who runs what),
  [ADR-0005](adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md) (the baseline that moves here),
  [ADR-0006](adr/ADR-0006-execution-environment-and-ansible-navigator.md) (the execution environment).

## In one paragraph

A person describes one cluster in an **environment file**, which holds no secret and lives outside
the collection, and starts a step with `make run`, which runs ansible-navigator in an **execution environment**
(one image with every tool). A **playbook per target** reads the file and runs these roles: `tofu` for the cloud
resources, `openshift_install` for the OpenShift installers, `gitops` for day 2 (it bootstraps **Argo CD**, which
installs what the suite needs on the cluster from the charts of the STARTX helm-repository, then `lsn-operator`
([ADR-0007](adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md))), and `check` to read the result against the
requirements of `lsn-operator` (and `lb_test`, a throwaway test of inbound port 25 through the load balancer). The
result is a cluster on which `lsn-operator` can deploy La Suite numérique. Whatever calls a cloud
API or writes to a cluster is run by a person, never by an automated session.

## The layers

```mermaid
flowchart TB
  subgraph person["The person who runs it (ADR-0004)"]
    ENV["Environment file<br/>one cluster, no secret,<br/>outside the collection"]
    RUN["make run<br/>ansible-navigator in the<br/>execution environment (ADR-0006)"]
    SEC["Inputs in ~/.config/lsn/secrets/<br/>pull secret, SSH key: passed by path"]
    CRED["Cloud credentials<br/>AWS_PROFILE, ~/.config/lsn/aws"]
  end
  subgraph col["Collection startx.lasuite_socle"]
    PB["Playbook per target<br/>aws_ipi, then aws_rosa, ..."]
    TOFU["role tofu<br/>init, plan to a file,<br/>apply that file only, output"]
    MOD["extensions/tofu<br/>modules and one root per target"]
    INST["role openshift_install<br/>pinned installer, install-config,<br/>create and destroy"]
    GIT["role gitops<br/>installs Argo CD, creates the Secrets<br/>from local files, applies one root Application"]
    CHK["role check<br/>read only"]
  end
  STATE[("S3 bucket<br/>OpenTofu state, versioned,<br/>one per environment (ADR-0003)")]
  CLOUD["Cloud resources<br/>network, DNS, buckets,<br/>managed clusters"]
  CLUSTER["Cluster<br/>OpenShift, OKD or managed Kubernetes"]
  OUT["Outputs outside every Git repository<br/>~/.local/share/lsn-socle/clusters/{cluster}/<br/>kubeconfig, kubeadmin password"]
  ARGO["Argo CD on the cluster<br/>installs the operators and lsn-operator<br/>from helm-repository charts (ADR-0007)"]
  COMPAT["lsn-operator compatibility.md"]
  OP["lsn-operator<br/>deploys La Suite numérique"]

  ENV --> RUN --> PB
  SEC -.-> INST
  CRED -.-> TOFU
  PB --> TOFU --> MOD --> CLOUD
  TOFU <--> STATE
  PB --> INST --> CLUSTER
  INST --> OUT
  CLOUD --> CLUSTER
  PB --> GIT --> ARGO
  ARGO --> CLUSTER
  PB --> CHK --> CLUSTER
  CHK -. compared with .-> COMPAT
  CLUSTER --> OP
```

Everything in the diagram exists as code, written and tested offline, **not run against a cloud yet**. The role
`gitops` installs the helm-repository charts `cluster-argocd` 21.3.513 and `suite` 21.3.509 (2026-12-28); `make test-gitops-chart` renders them as
the role does (see [the role](../roles/gitops/README.md)).

| Layer | What it holds | Status | Decided in |
|---|---|---|---|
| Environment file | The description of one cluster (target, region, sizes, versions, **paths** of the inputs). No secret. | **exists**: every `socle_*` key that the roles read is in [environment-file.md](environment-file.md), with the AWS and installer keys of T4 | ADR-0002, ADR-0004 |
| Playbook per target | One entry point per target, one step per run (`socle_step`). | **exist**, code done, not run: `state_bucket.yml`, `dns_zone.yml` and `aws_ipi.yml`, plus `tofu.yml` that runs one step of one root. The `gitops` and `check` steps exist (T5, T6) | ADR-0002 |
| Role `tofu` | Copies `extensions/tofu` to `<output dir>/tofu/` and runs OpenTofu there, never in the collection: `init` with the backend settings from the environment file, `plan` to a saved file (with its text and SHA-256), `apply` of that saved plan only, `output`. It calls `tofu` directly. | **exists** (WP-0001 T2), tested offline on a null root | ADR-0002, ADR-0003 |
| `extensions/tofu` | The reusable modules (state bucket, DNS zone, suite S3) and one OpenTofu root per target. | **exists**, code done, not run: modules `state_bucket`, `dns_zone` and `suite_s3`, roots `targets/state-bucket`, `targets/dns-zone` and `targets/aws-ipi`. The offline test root `tests/tofu/targets/null` is not part of the design | ADR-0002, ADR-0003 |
| Role `openshift_install` | A pinned `openshift-install`, the `install-config.yaml`, `create cluster` and `destroy cluster`; IPI on AWS first, then ABI and UPI. | **exists** for IPI on AWS (WP-0001 T4), tested offline (`install-config` and the refusals), code done, not run | ADR-0002 |
| Role `gitops` | Day 2 on OpenShift and OKD, replacing the planned `prerequisites` role: installs the chart `cluster-argocd`, then the root of chart `suite`, creates the Secrets that Argo CD must never carry from local files, applies one `AppProject` and one root `Application` on a pinned chart of the STARTX helm-repository, and waits until every `Application` is healthy and the `SuitePlatform` is `Available`. The operators themselves (cert-manager, CloudNativePG, a Keycloak operator, the OpenSearch operator, `lsn-operator`) are installed by Argo CD from helm-repository charts, not written here. On managed Kubernetes the path stays to be decided. | **exists** (WP-0001 T5), code done, not run; two passes (the GitOps operator, then the `ArgoCD` instance), and an existing GitOps `Subscription` is adopted. The chart repository and the operator version are set; the `cluster-argocd` version that ships the suite values and the keys of the stack parameters are **placeholders** until the helm-repository session confirms them | ADR-0007 |
| Role `check` | Read-only checks of a cluster against the requirements of the `lsn-operator` compatibility matrix. | **exists** (WP-0001 T6), code done, not run: reads the cluster with `kubernetes.core.k8s_info` and never a Secret, judges each check `PASS`, `WARN` or `FAIL`, writes `check-report.txt`; the `cluster` scope (8 checks) and the `day2` scope ([the checks](environment-file.md#the-checks)); expects the OKD catalog only on OKD | ADR-0002, ADR-0005, ADR-0007 |
| Role `lb_test` | A throwaway test of inbound TCP on port 25 through the AWS network load balancer (MetalLB cannot work in a VPC), open to one client address given on the command line. | **exists** (WP-0002 T6), code done, not run | WP-0002 |
| Skeleton, `make check`, CI | `galaxy.yml`, `meta/runtime.yml`, ansible-lint, `ansible-test sanity`, `tofu fmt` and `tofu validate` without a backend, the secret scan. | **exists** (WP-0001 T1) | ADR-0002, ADR-0004 |
| Execution environment | One image with ansible-core 2.22, the collection, `kubernetes.core`, OpenTofu, `oc`, `openshift-install` and the AWS CLI, pinned and checked; `ansible-navigator.yml` pins the published image by digest; `make ee-pull`, `ee-build` (a local build for the tests), `ee-check`, `run`, `test`. Every playbook runs through it, from a workstation, the Makefile and CI. Nothing secret is in the image. | **exists** (WP-0001 T2b), code done | ADR-0006 |

## A run, in order

The person runs each step with `make run PLAYBOOK=<playbook> ENV=<file> STEP=<step>`: the playbook runs in the execution
environment, on the files of the host. Every step except 8 exists (code done, **not run against a cloud yet**); step 8 is the job of `lsn-operator`, and step 10 is optional. The step is chosen with `STEP` (`socle_step`), never with tags
([ADR-0002](adr/ADR-0002-ansible-collection-layout.md)).

1. **Bootstrap the state bucket**, once per environment: `bootstrap-plan`, then `bootstrap-apply`, then `migrate`, with
   `state_bucket`. The module creates the S3 bucket on a local state, then its own state moves into the bucket.
2. **Create the DNS zone**, once per environment: `dns_zone` `plan`, `apply`, `output`. With `socle_dns.parent_zone`, OpenTofu
   also creates the delegation: one NS record in the parent zone, nothing else. Without it, a person adds the name servers
   as NS records in the parent zone.
3. **Plan and apply the cloud resources of the cluster** with `aws_ipi` `plan` and `apply` (the suite buckets; the zone is
   checked). `plan` writes a plan file, its text (`lsn-socle.tfplan.txt`) and its SHA-256. A person reads the text, then
   applies **that saved plan and nothing else**: the person gives its SHA-256 (`SHA=...`) and the role refuses any other plan.
4. **Write the installer input**: `install-config` writes `install-config.yaml` from the environment file and from the
   *files* of the pull secret and the SSH key. A person reads it.
5. **Install the cluster** with `install`: `openshift-install create cluster`, at a pinned version, about 40 to 60 minutes.
   The installer directory, the kubeconfig and the `kubeadmin` password are written outside every Git repository.
6. **Day 2 through Argo CD**: `gitops-render` writes the `AppProject` and the root `Application` for a person to read (no
   cluster call), then `gitops` installs Argo CD, creates the Secrets from local files, applies them and waits until every
   `Application` is `Healthy` and the `SuitePlatform` is `Available`. Argo CD installs the operators and `lsn-operator`
   from helm-repository charts. Code done against `cluster-argocd` 21.3.513 and `suite` 21.3.509 (run once on a cluster with `cluster-argocd` 21.3.474),
   not run with them on a cluster yet.
7. **Check**, read only: `check-cluster` (the cluster) then `check` (also day 2): the cluster meets what `lsn-operator`
   needs. Each is `PASS`, `WARN` or `FAIL`, in `check-report.txt`.
8. **Hand over** to `lsn-operator`: install it through OLM and create a `Suite` (not part of this
   repository).
9. **Tear down**, when the cluster was a throwaway: `destroy-cluster` (`openshift-install destroy cluster`, with the cluster
   name typed by the person), then `destroy-plan` and `destroy-apply`.
10. **Optional test of port 25**, between the install and the teardown: `port25-apply`, `port25-read`, `port25-delete`.

## Where things live

| What | Where | Rule |
|---|---|---|
| Environment file | outside the collection, in the repository of the person or the customer | holds paths, never values |
| Pull secret, SSH key | `~/.config/lsn/secrets/` (directory mode 700, files 600) | passed by path |
| Cloud credentials | the usual mechanism of the provider | the collection never reads or writes them |
| Installer directory, kubeconfig, `kubeadmin` password | `~/.local/share/lsn-socle/clusters/<cluster>/installer/` by default | `make run` and the roles refuse a path inside a Git repository, and one outside `~/.local/share/lsn-socle` |
| Local state of the bootstrap | `~/.local/share/lsn-socle/environments/<environment>/` by default | until it moves into the bucket; refused inside a Git repository |
| OpenTofu work directory | `<output dir>/tofu/`, a copy of `extensions/tofu` made by the role | the code never runs inside the collection; the output directory is refused inside a Git repository |
| OpenTofu state | one S3 bucket per environment, key `<cluster>/<target>.tfstate` | versioned, encrypted, locked with the native lock file; access limited to the people who run the tools |
| Secret values in a task | Ansible `no_log: true` | on every task that handles one |
| Execution environment | the image `quay.io/startx_lsn/lsn-socle-ee`, pinned by digest (`make ee-pull`), or `make ee-build` locally | holds tools only: no credential, pull secret, kubeconfig or state. `make run` mounts the secrets directory and `~/.aws/` read-only, at the same paths as on the host |

## What stays outside

- **The suite itself.** `lsn-operator` deploys La Suite numérique; `lsn-socle` stops at a cluster that meets its
  [compatibility matrix](https://github.com/startxfr/lsn-operator/blob/main/docs/compatibility.md).
- **The lab and the operator gates.** The hand-built OpenShift baseline moves here block by block (ADR-0005); the
  lab environments and the gates of `lsn-operator` stay in
  [lsn-startx-context](https://github.com/startxfr/lsn-startx-context/tree/main/environments/openshift).
- **Anything that calls a cloud.** Sessions of Claude write the code and run offline checks only.
