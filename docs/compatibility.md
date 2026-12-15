# Compatibility

What `lsn-socle` builds, on which targets and with which versions, and for which `lsn-operator`.
One target has been run end to end: the compact cluster on AWS, on 2026-12-13 (`lsnsocle-c3`, see its row and the
[report](reports/2026-12-13-compact-run-c3.md)). That run used the execution environment `lsn-socle-ee@sha256:d34e276e…a421` and the
code that existed that day. **The changes of 2026-12-14** (the S3 and namespace checks, the root Application of `application.vars` only, the namespaces
created as the administrator, the check of the names in the Applications, the filtered `tofu` errors and the permissions of the installer directory) **are tested offline only**; the next cluster is their first run. The
other rows are in progress or *planned*. A row becomes `tested` only when a person has run the target end to end and written the date here.

What a cluster must provide for `lsn-operator` is decided by the operator, in its own
[compatibility matrix](https://github.com/startxfr/lsn-operator/blob/main/docs/compatibility.md).
The `check` role ([WP-0001](wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T6) reads that matrix, so this page
and the operator's must stay in step: when a row of the operator changes, review the rows here.

## Tools of the collection

| Tool | Minimum | Tested in CI | Why |
|---|---|---|---|
| ansible-core | 2.22 (Python 3.13 or later on the controller) | 2.22 | [ADR-0002](adr/ADR-0002-ansible-collection-layout.md): 2.18 and 2.19 are past their end of life |
| OpenTofu | 1.10 | 1.13.11 | [ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md): native locking of the S3 state |
| ansible-lint | | 26.11.1 | `make lint` |
| ansible-test | | with ansible-core 2.22 | `make sanity` |
| gitleaks | | 8.30.1 | secret scan of the history ([ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md)) |

## Statuses

| Status | Meaning |
|---|---|
| `planned` | decided, no code that runs it |
| `in progress` | code exists and passes the offline checks; nobody has run it against a cloud or a cluster |
| `tested on <date>` | a person ran it end to end on that date: the cluster came up, `check.yml` passed, `lsn-operator` installed and a `Suite` became `Available`; the teardown left no resource of the run |
| `supported` | not used yet. To define by an ADR once a target is `tested` and kept in step with the operator |

## Targets

Order of the work: [README](../README.md#roadmap). The columns after *Status* are filled by the run.

| Target | Where | Cluster | Cluster version | Shape | Status | Tested on | Work |
|---|---|---|---|---|---|---|---|
| `aws_ipi` | AWS | OpenShift, IPI | 4.22 (the lab runs 4.22.24) | single node | in progress | | [WP-0001](wp/WP-0001-aws-ipi-sno-and-prerequisites.md) |
| `aws_ipi` | AWS | OKD, IPI | 4.22 | single node | in progress | | [WP-0002](wp/WP-0002-okd-sno-and-compact-cluster.md) |
| `aws_ipi` | AWS | OpenShift, IPI | 4.22 (the run used 4.22.24) | compact (3 nodes, 3 × `m6i.2xlarge`) | tested on 2026-12-13 (execution environment `d34e276e…a421`; the changes of 2026-12-14 are tested offline only) | 2026-12-13 | [WP-0002](wp/WP-0002-okd-sno-and-compact-cluster.md), [report](reports/2026-12-13-compact-run-c3.md) |
| `aws_rosa` | AWS | ROSA | | | planned | | [WP-0003](wp/WP-0003-aws-rosa.md) (draft) |
| `aws_eks` | AWS | EKS | | | planned | | [WP-0004](wp/WP-0004-aws-eks.md) (draft) |
| Azure | Azure | ARO; AKS; OpenShift on bare metal or VM instances | | | planned | | no WP yet |
| Google Cloud | Google Cloud | GKE; OpenShift on bare metal or VM instances | | | planned | | no WP yet |
| Scaleway | Scaleway | Kapsule; OpenShift on Elastic Metal | | | planned | | no WP yet |
| OVHcloud | OVHcloud | Managed Kubernetes; OpenShift on bare metal | | | planned | | no WP yet |
| Hetzner | Hetzner | OpenShift on dedicated servers; Kubernetes only if a managed offer exists (to check) | | | planned | | no WP yet |
| On premises | your data centre | OpenShift: Agent-based Installer, IPI on bare metal, UPI when needed; OKD | | | planned | | no WP yet |

The compact row was run on 2026-12-13 (`lsnsocle-c3`): install, `check-cluster` (8 of 8 PASS), day 2 through Argo CD (16 Applications Healthy and
Synced, `lsn-operator` v0.10.0 from `cluster-argocd` 21.3.474), `check`, the Suite `suite` Available, then the destroy and a
`teardown-check` with 6 of 6 PASS. What the row does not say: the lab Suite `allinone` was not measured (the 47.3% CPU and 40.4% memory requested are
for the platform and the Suite that GitOps deploys, [ADR-0010](adr/ADR-0010-compact-cluster-and-okd-on-aws.md)); the port 25 test through the
NLB was not run; the Argo CD survival test and the live `bind` tests of `lsn-operator` v0.11 are for the next cluster; there is one
`check` warning (user workload monitoring not enabled).

The lab cluster `lsnsno` (OpenShift 4.22.24, single node, AWS `eu-north-1`) was **built by hand**
for lsn-startx-context [WP-0003](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0003-openshift-platform-baseline.md).
It is not a run of this collection and does not count as `tested`.

## Releases of the collection

The first row appears with the first release (`0.1.0` is the version in `galaxy.yml`, not released).
One row per release and target that was run.

| `lsn-socle` | Target | Cluster version | `lsn-operator` tested | Date | Notes |
|---|---|---|---|---|---|
| none yet | | | | | |

## How to update this page

- After a real run of a target (task T7 of its WP): set the status to `tested on <date>`, fill the cluster version
  and the `lsn-operator` version that was installed, and add the row of the release in the last table.
- When `lsn-operator` publishes a release or changes the requirements of a cluster: review the rows,
  and say in *Notes* if a target was not run again.
- A target that moves from `planned` to `in progress` has its WP; a target without a WP stays `planned`.
