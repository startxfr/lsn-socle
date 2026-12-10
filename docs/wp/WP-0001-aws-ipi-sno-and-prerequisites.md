# WP-0001: OpenShift single node on AWS (IPI) and the suite prerequisites

- Status: ready (target 2027-01-15)
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-10
- Related: [ADR-0002](../adr/ADR-0002-ansible-collection-layout.md), [ADR-0003](../adr/ADR-0003-opentofu-state-on-s3.md),
  [ADR-0004](../adr/ADR-0004-secrets-and-who-runs-what.md), [ADR-0005](../adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md),
  lsn-startx-context [WP-0003](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0003-openshift-platform-baseline.md)
  (the hand-built lab), lsn-operator [compatibility.md](https://github.com/startxfr/lsn-operator/blob/main/docs/compatibility.md)

## Objective

The lab single node (OpenShift 4.22 IPI on AWS, built by hand for lsn-startx-context WP-0003)
can be rebuilt from this collection: a person describes it in an environment file, runs the
documented commands, and gets a cluster with the suite prerequisites on which lsn-operator
installs and a `Suite` becomes available.

## Scope

- In:
  - the collection skeleton, CI and `make check` ([ADR-0002](../adr/ADR-0002-ansible-collection-layout.md));
  - the state bucket module and its bootstrap ([ADR-0003](../adr/ADR-0003-opentofu-state-on-s3.md));
  - the target `aws-ipi`, single node: OpenTofu for what the installer does not create
    (DNS delegation if needed, suite S3 buckets and their IAM user), the `openshift_install`
    role for the cluster;
  - the `prerequisites` and `check` roles, from lsn-startx-context `environments/openshift`
    (moves 1 to 4 of [ADR-0005](../adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md));
  - a full teardown (`openshift-install destroy`, then `tofu destroy`).
- Out: ROSA, EKS and the other targets; OKD and the compact cluster
  ([WP-0002](WP-0002-okd-sno-and-compact-cluster.md)); taking over the existing lab cluster
  `lsnsno` (it stays as built); the CloudNativePG Barman Cloud plugin (needed by lsn-operator
  `v0.10` backups, operator WP-0007, to add as soon as its version is known); production hardening.

## Tasks

- [x] **T1 Skeleton.** `galaxy.yml`, `meta/runtime.yml`, `requirements.yml`, `.ansible-lint`,
      `Makefile` (`make check`: ansible-lint, ansible-test sanity, tofu fmt and validate), CI
      workflow with the same checks and the gitleaks scan. *(lsn-socle, 1 d)*
      Done 2026-12-10: workflow `Checks` (ansible-lint 26.11.1; sanity on ansible-core 2.22;
      OpenTofu 1.13.11 fmt and validate without a backend), `Secret scan` from ee76915.
- [ ] **T2 `tofu` role.** init with backend settings from the environment file, plan to a
      saved file, apply of that file only, outputs; confirm `community.general.terraform` with
      `binary_path` for OpenTofu, else call `tofu` directly. *(lsn-socle, 1 d)*
- [ ] **T3 State bucket.** Module `state_bucket` and the bootstrap procedure; the user runs it
      once for the STARTX lab account. *(lsn-socle 0.5 d, user run)*
- [ ] **T4 Target `aws-ipi`.** OpenTofu root (DNS if the base domain zone needs it, suite S3
      buckets, CORS, IAM user and policy from `environments/openshift/s3/`); role
      `openshift_install`: pinned 4.22.z installer, `install-config.yaml` from the environment
      file (`controlPlane.replicas: 1`, `compute.replicas: 0`, `m6i.4xlarge`, region),
      `create cluster`, outputs outside every repository. Playbook `aws_ipi.yml`. *(lsn-socle, 3 d)*
- [ ] **T5 `prerequisites` role.** Subscriptions pinned with `installPlanApproval: Manual` and
      `startingCSV` (cert-manager, CloudNativePG, RHBK), the OpenSearch operator with Helm, its
      SCC, RBAC and Tuned profile, user workload monitoring, default StorageClass check; on
      OpenShift first, written so that Kubernetes targets can reuse it. *(lsn-socle, 3 d)*
- [ ] **T6 `check` role.** The read-only checks of `preflight.sh`, plus the cluster
      requirements of lsn-operator `compatibility.md`; tried read-only on the lab `lsnsno`
      with the lab kubeconfig rules. *(lsn-socle, 2 d)*
- [ ] **T7 First real run.** The user runs `aws_ipi.yml` for a throwaway cluster (name and
      region to agree), then `prerequisites.yml` and `check.yml`; lsn-operator's latest
      release is installed through OLM and a `Suite` becomes `Available` (with lsn-assist or
      lsn-operator); then a full teardown. *(user, ~0.5 d plus ~1 h of install; a few dollars of EC2)*
- [ ] **T8 Docs and hand-over.** README usage, `examples/aws-ipi-sno.yml.example`; propose to
      lsn-main the lsn-startx-context side of moves 1 to 4 and a line for WP-0010.
      *(lsn-socle, 1 d)*

## Done criteria

- `make check` and CI pass on `devel`.
- From a workstation with only the inputs of [ADR-0004](../adr/ADR-0004-secrets-and-who-runs-what.md),
  the documented commands give an OpenShift 4.22 single node with the prerequisites, and
  `check.yml` passes on it.
- lsn-operator installs on it and a `Suite` reaches `Available`.
- The teardown leaves no resource of the run in the account (checked by the user).

## Upstream contribution

None.

## Notes

- Open questions for the user before T3/T4: the AWS account and region of the runs (the lab is
  in `eu-north-1`), whether the base domain `startx.fr` has a Route 53 zone usable by the
  installer or a delegated sub-zone is needed, the OpenShift version pin (lab: 4.22.24), and
  the name of the throwaway cluster.
- Source material: lsn-startx-context `environments/openshift/` and the WP-0003 install log.
