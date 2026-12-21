# WP-0001: OpenShift single node on AWS (IPI) and the suite prerequisites

- Status: in progress (T3 run by the user; T7 started 2026-12-11: B2 applied, the install of `lsnsocle-t1` running; target 2027-01-15)
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-11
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
- [x] **T2 `tofu` role.** init with backend settings from the environment file, plan to a
      saved file, apply of that file only, outputs; confirm `community.general.terraform` with
      `binary_path` for OpenTofu, else call `tofu` directly. *(lsn-socle, 1 d)*
      Done 2026-12-10: `roles/tofu` calls `tofu` directly (ADR-0002), runs in
      `<output dir>/tofu/`, binds apply to the plan's SHA-256; playbook `tofu.yml`; offline
      test `make test-tofu` (plan, refused apply, refused output dir in Git), also in CI.
- [x] **T2b Execution environment** ([ADR-0006](../adr/ADR-0006-execution-environment-and-ansible-navigator.md),
      user decision of 2026-12-10, before the first run by the user). `execution-environment.yml`
      (UBI 10 minimal, Python 3.14, ansible-core 2.22, the collection and `kubernetes.core`, pinned
      OpenTofu, `oc`, `openshift-install`, AWS CLI), `ansible-navigator.yml`, `make ee-build`,
      `ee-check`, `run`, the role tests in the EE, a CI workflow that builds the EE and publishes it to
      `quay.io/startx_lsn/lsn-socle-ee` from `devel`. *(lsn-socle, 1.5 d)*
      Done 2026-12-10: published from `devel`, pinned by digest in `ansible-navigator.yml` and moved
      with `make ee-pin` after each green CI; the user's runs use it.
- [x] **T3 State bucket.** Module `state_bucket` and the bootstrap procedure; the user runs it
      once for the STARTX lab account. *(lsn-socle 0.5 d, user run)*
      Code done 2026-12-10: module `state_bucket` (versioning, SSE-S3 or KMS, public access
      blocked, TLS only, old versions expired after 365 days, `prevent_destroy`), root
      `targets/state-bucket` (provider limited to `socle_aws.account_id`, tag
      `lsn-socle-environment`), playbook `state_bucket.yml` (steps `bootstrap-plan`,
      `bootstrap-apply`, `migrate`, then `plan` / `apply` / `output`),
      `examples/environment.yml.example`. **Run by the user on the lab account, 2026-12-10/11**
      (Part A of the first-run guide, each plan reviewed before its apply): bucket
      `startx-lsn-socle-state-lab` in eu-north-1 (7 resources), state migrated into it, then the DNS
      zone `lsnsocle.startx.fr` with its NS delegation in `startx.fr` (2 resources; nothing else in the
      parent zone), resolving. The first try found two gaps, fixed in 04ea846: an account ID with dashes
      passed the dry run, and an unset `AWS_PROFILE` skipped the credential check silently.
- [ ] **T4 Target `aws-ipi`.** OpenTofu root (DNS if the base domain zone needs it, suite S3
      buckets, CORS, IAM user and policy from `environments/openshift/s3/`); role
      `openshift_install`: pinned 4.22.z installer, `install-config.yaml` from the environment
      file (`controlPlane.replicas: 1`, `compute.replicas: 0`, `m6i.4xlarge`, region),
      `create cluster`, outputs outside every repository. Playbook `aws_ipi.yml`. *(lsn-socle, 3 d)*
      Code done 2026-12-10, not run: module `dns_zone` and root `targets/dns-zone` (the zone
      outlives the clusters, `prevent_destroy`, playbook `dns_zone.yml`; NS delegation by the user,
      or by OpenTofu when the parent zone is in the account), module `suite_s3` (sets of three
      buckets, CORS PUT on drive and messages, TLS 1.2 only, one IAM user per set, **no access key
      in OpenTofu**: the user creates it), root `targets/aws-ipi` (checks the zone at plan time),
      role `openshift_install` (`install-config` offline, `install` and `destroy` with the
      installer checked against the mirror's `sha256sum.txt`, `destroy` only with
      `openshift_install_confirm_destroy=<cluster>`, `no_log` on the pull secret and the installer
      output), playbook `aws_ipi.yml` (steps plan, apply, install-config, install, destroy-cluster,
      destroy-plan, destroy-apply), offline test `make test-openshift-install`.
      First run 2026-12-11 (T7): plan reviewed (22 to add: 3 buckets, 2 CORS, the IAM user and its
      policy) and applied; `install-config.yaml` reviewed without its pull secret; install started.
- [ ] **T5 `gitops` role** ([ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md),
      replaces the `prerequisites` role). Install `cluster-argocd` pinned and wait for it; create
      the Secrets Argo CD must not carry (`lasuite-s3` from local files); apply one `AppProject` and
      the root `Application` on the pinned helm-repository chart of the whole stack; wait for the
      `Application`s `Healthy` and the `SuitePlatform` `Available`. Written against placeholders
      until the helm-repository session gives chart names, versions and root values; step
      `gitops` of `aws_ipi.yml`. *(lsn-socle, 2 d; the charts are not ours)*
      Code done 2026-12-10 against placeholders, not run: role `gitops` (`render` offline,
      `apply`), steps `gitops-render` and `gitops` of `aws_ipi.yml`, playbook `gitops.yml` for an
      existing cluster, helm 3.22.2 in the EE, offline test `make test-gitops`. Then the answers of
      helm-hachley: S3 release index, two passes, operator `gitops-1.22` / `v1.22.6` Automatic in
      `openshift-gitops-operator` (created by the role), `config.infra: false`, adoption of an existing
      GitOps Subscription, root = `cluster-argocd` with `values-aoa-lasuite.yaml`.
      On the published charts 2026-12-11 (3d855ef, 5f41b9d): default `cluster-argocd` 21.3.440, whose
      root installs `lsn-operator` v0.8.0, then 21.3.467 (`lsn-operator` v0.8.1); both passes on `values-lasuite-gitops.yaml`; takeover of the
      operator's ArgoCD with the Helm ownership; `make test-gitops-chart` renders the published chart.
- [ ] **T6 `check` role.** The read-only checks of `preflight.sh`, plus the cluster
      requirements of lsn-operator `compatibility.md` and the health of the Argo CD `Application`s;
      code done 2026-12-10, not run: role `check` (scopes `cluster` and `day2`, reads with `k8s_info`
      only, never a Secret, report in `<output dir>/check-report.txt`, fails on a FAIL), steps
      `check-cluster` and `check` of `aws_ipi.yml`, playbook `check.yml` with `make run …
      KUBECONFIG_FILE=<path>` for another cluster, offline test `make test-check`;
      **read against the lab 2026-12-10** (lsn-socle, read-only, `~/.kube/lsnsno.kubeconfig`, no AWS
      call, allowed by lsn-main): scope `cluster` 8 PASS (4.22.24, 15.5 vCPU and 60.7 GiB, `gp3-csi`,
      `apps.lsnsno.startx.fr`, catalogs READY); scope `day2` 16 PASS and 1 expected FAIL, Argo CD
      Applications: the hand-built lab has none of the projects `lasuite` or `lsn-socle-root`. The run
      found two check bugs, fixed: the report directory was not created, and Applications of other
      projects (`cluster-admin`) were counted; tried read-only on the lab `lsnsno`
      with the lab kubeconfig rules. *(lsn-socle, 2 d)*
- [ ] **T7 First real run.** The user runs `aws_ipi.yml` for a throwaway cluster (name and
      region to agree), then the steps `gitops` and `check`; lsn-operator's latest
      release is installed through OLM and a `Suite` becomes `Available` (with lsn-assist or
      lsn-operator); then a full teardown. *(user, ~0.5 d plus ~1 h of install; a few dollars of EC2)*
- [ ] **T8 Docs and hand-over.** (Started 2026-12-10: the run sheets of T3 and T7 are the user-guide
      page [first-run-aws-ipi.md](../user-guide/first-run-aws-ipi.md), marked "not run yet".) README usage, `examples/aws-ipi-sno.yml.example`; propose to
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

- **Decisions needed** before the first real run. Each row says which task waits for it; write the
  answer and its date in the last column when it is given.

  | Decision | Options | Recommended | Who decides | Needed by | Answer |
  |---|---|---|---|---|---|
  | AWS account and region of the runs | the account of the lab in `eu-north-1`; another account or region (for example `eu-west-3`) | the account and region of the lab: the quotas, the instance type `m6i.4xlarge` and the suite buckets are known to work there | the user | T3 (the state bucket lives in the account of the environment) | the lab account, `eu-north-1` (user, 2026-12-10) |
  | DNS of the cluster | a Route 53 hosted zone for `startx.fr` that the installer can use; a sub-zone of `startx.fr` delegated to a new hosted zone | a delegated sub-zone for the runs: the installer then writes only in that zone and the zone of `startx.fr` stays untouched | the user (the DNS of `startx.fr`) | T4 (the OpenTofu root and the `install-config.yaml` base domain) | a delegated sub-zone of `startx.fr` (user, 2026-12-10), named `lsnsocle.startx.fr` (user, 2026-12-10): a cluster is `<cluster>.lsnsocle.startx.fr`, its apps `apps.<cluster>.lsnsocle.startx.fr`. `startx.fr` is in Route 53 in the lab account (user, 2026-12-10): the environment file sets `socle_dns.parent_zone: startx.fr` and OpenTofu creates the delegation, one NS record and nothing else in that production zone (offline test `make tofu-test`); its ID is never written |
  | OpenShift version pin | `4.22.24`, the version of the lab; the latest `4.22.z` at the time of the run | `4.22.24`, written in the environment file; move the pin by a task after a run on the new version, and keep it in step with the operator `compatibility.md` | lsn-main, with the user | T4 (the pinned installer) | `4.22.24`, like the lab (user, 2026-12-10) |
  | Name of the throwaway cluster | any short name that is a DNS label (lowercase letters, digits and hyphens, starting with a letter and ending with a letter or digit, 2 to 19 characters, without a double dash: round 10 of lsn-security), unlike `lsnsno` (the lab); the installer shortens it inside the infrastructure ID of the AWS resources, so keep it short. The exact limits of the 4.22 installer are checked in T4 | a name that says it is a test and is not the lab, such as `lsnsocle-t1`; it appears in the cluster DNS names and in the run tag | the user | T7 (the first real run); T4 uses a placeholder in `examples/` | `lsnsocle-t1`, then `-t2`, `-t3` for later runs (user, 2026-12-10) |
  | Run tag for the teardown check | tag every resource of a run with `lsn-socle=<cluster>` (OpenTofu `default_tags`, and `platform.aws.userTags` in `install-config.yaml`); no tag, and a check by names | the tag `lsn-socle=<cluster>`, and a read-only listing command by tag that the user runs after the teardown: it makes the done criterion "no resource of the run left" checkable | lsn-socle proposes, lsn-main validates | T4 (put the tag on everything) and T7 (the teardown check) | `lsn-socle=<cluster>` on every resource of a run; the state bucket outlives the runs and gets `lsn-socle-environment=<env>` instead; the teardown check lists both `lsn-socle=<cluster>` and the installer's `kubernetes.io/cluster/<infraID>=owned`, the infraID read from `metadata.json` in the output directory (lsn-main, 2026-12-10) |

- Source material: lsn-startx-context `environments/openshift/` and the WP-0003 install log.
