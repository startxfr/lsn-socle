# WP-0002: OKD single node on AWS and the compact 3-node cluster

- Status: draft (target 2027-02-19, two weeks before the lsn-operator `v0.12` gate of 2027-03-05)
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-25 (T13 the finalizer guard and T14 the mutation tests without real tools, v0.12 backlog)
- Design: [ADR-0010](../adr/ADR-0010-compact-cluster-and-okd-on-aws.md) (2026-12-12, accepted by the user on 2026-12-19, the `allinone` measure stays open): sizing, cost, sourcing, and what is not known.
- Related: [WP-0001](WP-0001-aws-ipi-sno-and-prerequisites.md), [ADR-0005](../adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md),
  [ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md),
  lsn-startx-context [WP-0012](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0012-openshift-baseline-compact-okd.md)
  (taken over by this WP), [WP-0010](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0010-release-roadmap.md)

## Objective

The `v0.12` gate of lsn-operator, and later the bench gate of `v1.0.0-rc.1`, have an OKD single
node on AWS and a compact 3-node OpenShift cluster, both built from this collection, with day 2
through Argo CD (ADR-0007), and both passing `check` (scope `day2`).

## Scope

- In (from lsn-startx-context WP-0012):
  - OKD single node on AWS (user decision of 2026-12-09), with the community equivalents of the Red
    Hat building blocks; Keycloak and cert-manager tested at least;
  - a compact 3-node OpenShift cluster with the prerequisites, set up in January 2027;
  - inbound TCP on port 25: MetalLB L2 where the network allows it, else the cloud load balancer;
  - S3 through an ODF `ObjectBucketClaim` on the compact cluster, if it runs ODF;
  - optional: the multi-environment options of lsn-operator ADR-0010 (tainted pools).
- Out: the apps, production hardening, GPU; a bare-metal or on-premises target (it would be a WP of
  its own, see the decisions).

## What exists and is reused (WP-0001)

| Piece | Reuse for OKD single node | Reuse for the compact cluster |
|---|---|---|
| State bucket, DNS zone (`state_bucket.yml`, `dns_zone.yml`) | as is (same environment) | as is |
| Target `aws-ipi` (OpenTofu root, suite S3, `aws_ipi.yml`) | as is | as is |
| Role `openshift_install` | needs an OKD source (below) | as is: `socle_openshift.control_plane_replicas: 3`, `compute_replicas: 0` (the role already accepts 3); the control plane nodes become schedulable |
| Role `gitops` | `cnpgSource` already switches to `community-operators` on OKD; the GitOps operator does not exist on OKD (below) | as is |
| Role `check` | the catalogs differ (below) | as is |
| Execution environment | as is (the OKD installer is fetched by the role) | as is |

## What is new

1. **OKD in `openshift_install`** (lsn-socle, 0.5 d): `socle_openshift.distribution: ocp|okd`; for OKD
   the installer comes from the `okd-project/okd` GitHub release, checked against its
   `sha256sum.txt` (signed); no Red Hat pull secret (OKD accepts a placeholder one); offline test
   cases. Latest 4.22: `4.22.0-okd-scos.9` (2026-09-01); OKD's current stable line is 5.0.
2. **OKD in `check`** (lsn-socle, 0.25 d): OKD has the `community-operators` catalog only; the
   expected catalogs follow the distribution.
3. **Day 2 on OKD** (helm-hachley first, then lsn-socle 1 d): the Red Hat operators are not on OKD.
   - GitOps: `openshift-gitops-operator` is a Red Hat package; OKD has the community `argocd-operator`
     (other package, namespace and instance names). `cluster-argocd` and `values-lasuite-gitops.yaml`
     need an OKD variant, then the `gitops` role a distribution-aware pass 1.
   - cert-manager: the community package instead of the Red Hat one (`cluster-certmanager`).
   - Keycloak: the community Keycloak operator instead of RHBK (`cluster-rhbk` or a new chart);
     helm-hachley flagged it as untested; lsn-operator tests it on kind (community `26.6.4`, CI e2e).
   - CloudNativePG: done (`cnpgSource`); OpenSearch and lsn-operator: unchanged (Helm and our own
     CatalogSource).
4. **Port 25 on AWS** (lsn-socle, 0.25 d): the NLB test of lsn-startx-context
   `environments/openshift/tests/port25-nlb.yaml` as a step of `check` or a test playbook, since
   MetalLB L2 cannot work in a VPC.
5. **Sizing defaults per shape** (lsn-socle, 0.25 d): the compact cluster needs other instance types
   than the single node (see the cost table).

## Decisions (taken on 2026-12-10)

| Decision | Options | Recommended | Needed by | Answer |
|---|---|---|---|---|
| Where the compact cluster runs | **a)** AWS IPI, 3 nodes (code ready; no MetalLB L2, the NLB instead); **b)** cloud bare metal (Scaleway Elastic Metal, Hetzner) with the Agent-based Installer (a new target, about 5 to 10 days, MetalLB only if the provider gives a shared L2); **c)** a STARTX on-premises lab, if one exists (ABI, MetalLB possible) | a): it meets the `v0.12` date with code that exists; MetalLB moves to the bare-metal WP | January 2027 | AWS IPI, 3 nodes, the NLB instead of MetalLB (user, 2026-12-10) |
| ODF on the compact cluster | with ODF (OBC tested, needs bigger nodes and an ODF entitlement) or without (the external S3 as on the single node) | without for `v0.12`; ODF when lsn-operator WP-0009 needs it | sizing of the compact run | no ODF for `v0.12` (lsn-main, 2026-12-10) |
| OKD version | `4.22.0-okd-scos.9` (same minor as the OCP lab, no release since 2026-09-01) or `5.0.0-okd-scos.*` (the current stable line) | 4.22: compare like with like with OCP 4.22; 5.0 when OCP moves | task 1 | `4.22.0-okd-scos.9` (user, 2026-12-10) |
| Day 2 on OKD | helm-hachley writes OKD variants (community GitOps, cert-manager, Keycloak) or lsn-socle installs them directly on OKD | the charts: one day-2 path (ADR-0007) | task 3 | OKD variants of the helm-repository charts, then a distribution-aware pass 1 in `gitops` (user, 2026-12-10) |
| Community Keycloak operator on OKD | accept it as tested by lsn-operator's kind e2e, or test it on the OKD run first | test it on the OKD run, before the `v0.12` gate | the OKD run | tested on the OKD run, before the gate (lsn-main, 2026-12-10) |
| Run budget | keep both clusters up until the gate (24/7), or throwaway runs started for each test | throwaway runs, plus one cluster kept for the gate week | before the first run | throwaway runs, plus one cluster kept only for the `v0.12` gate week (user, 2026-12-10) |

Rough cost on demand, before tax, to confirm with the AWS calculator (eu-north-1 or eu-west-3, from
the WP-0003 figures of the single node):

| Cluster | Nodes | Per month, 24/7 | One run (about 3 h) |
|---|---|---|---|
| OKD single node | 1 × `m6i.4xlarge`, 250 GiB gp3 | about $850 to 950 (as the OCP single node) | about $5 |
| Compact, without ODF | 3 × `m6i.2xlarge` (24 vCPU, 96 GiB in all), 3 × 150 GiB gp3 | about $1,100 to 1,300 | about $6 |
| Compact, with ODF | 3 × `m6i.4xlarge` (ODF needs about 30 vCPU and 72 GiB), plus OSD volumes | about $2,200 to 2,600 | about $11 |

## Tasks

- [x] T1 OKD in `openshift_install` (new 1). *(lsn-socle, 0.5 d)* Done 2026-12-10, offline:
      `socle_openshift.distribution: okd`, the installer from the `okd-project/okd` release, its
      `sha256sum.txt` verified with the OKD release key (from `https://www.okd.io/okd-maintainers.pub`
      as the OKD docs give it, fingerprint `82E40BC298E7F5D2877586FDF23087F7B3AF7E5A`, shipped in the
      role and checked) before the archive is checked against it; `gnupg2` in the EE; the
      placeholder pull secret of the OKD docs when no file is given; offline test with the real
      signed checksums of `4.22.0-okd-scos.9` and a tampered copy.
- [x] T2 OKD in `check` (new 2). *(lsn-socle, 0.25 d)* Done 2026-12-10: on OKD only
      `community-operators` is expected.
- [ ] T3 Day 2 on OKD (new 3): charts by helm-hachley, then the `gitops` role. *(helm-hachley; lsn-socle 1 d)*
      Read on the first OKD run (2026-12-12): `community-operators` is the only catalog; `argocd-operator` (alpha),
      `cert-manager` (candidate, stable) and `keycloak-operator` (alpha, candidate, fast) exist, **CloudNativePG does
      not**. Analysis and the variant of each building block: [ADR-0010](../adr/ADR-0010-compact-cluster-and-okd-on-aws.md),
      section "OKD day 2". Order: (1) read the CSV, install modes and CRD versions of the three packages (free, on the next OKD
      cluster); (2) helm-hachley: an OKD values file for the Argo CD pass 1 and 2 and for the root, and CloudNativePG packed as a
      dependency of the signed `cluster-cloudnativedb`; (3) the role: distribution defaults, the refusal goes; (4) a day 2 run on OKD,
      with the read of the ClusterRole of the community Argo CD operator before ADR-0009 is extended to OKD.
      Three rules from lsn-security: the upstream CNPG archive is verified before it is packed, the three community operators
      are `Manual` with a pinned startingCSV (the role approves only the pinned plan), and tag-referenced images are a recorded gap.
      The role approves the first InstallPlan only under five conditions (exact CSV set, first install, our Subscription and
      catalog, bundle digest, resourceVersion precondition), each refusal with an offline test (lsn-main chose this, 2026-12-12).
      From lsn-security (2026-12-13, lsn-operator N1): the SuitePlatform has `spec.network.policies.cloudNativePGNamespace`, whose default on
      OpenShift is `openshift-operators`; our OKD path runs CNPG in `cnpg-system`, so the OKD values must set
      `cloudNativePGNamespace: cnpg-system`, or CNPG is blocked (fail closed). Offline test: the OKD render carries it.
- [x] T4 OKD single-node run by the user. Done 2026-12-12 (UTC): install 11:22 to 12:01, `check-cluster` PASS, then a time-boxed trial of
      the day 2 chain by hand (CloudNativePG, community Keycloak 26.8.2, lsn-operator v0.10.0-rc.2, a SuitePlatform, a Suite with Docs
      and a dummy S3: the realm and the client were created), the community Argo CD operator and its rights (cluster-admin unless
      `defaultClusterScopedRoleDisabled: true`), teardown. Not run: `gitops`, `check` with the CRDs, cert-manager (the community
      version 1.16.5 was refused for the supported path). Results and decisions: [ADR-0010](../adr/ADR-0010-compact-cluster-and-okd-on-aws.md),
      section "The OKD trial of 2026-12-12". The `teardown-check` of this cluster is not run again (user decision, 2026-12-13): the EC2 reads of
      2026-12-12 are the accepted proof, recorded in the same ADR; four tagging reads of 2026-12-13 (two tags, two regions) were empty, also recorded there with
      what they do not cover (Route 53 records, IAM roles and instance profiles). *(user)*
- [ ] T5 Decide where the compact cluster runs, and ODF.
- [ ] T6 Compact cluster on AWS (if T5 says so; run done 2026-12-13 except the port 25 test, below): sizing defaults (new 5), the port 25 NLB test (new 4),
      the run by the user with `check`; teardown. *(lsn-socle 0.5 d; user 0.5 d)*
      Code done 2026-12-10, offline: sizing per shape in `openshift_install` (`sno` m6i.4xlarge
      250 GiB, `compact` m6i.2xlarge 150 GiB, `standard` m6i.xlarge control plane and m6i.2xlarge
      workers; the environment file wins); role `lb_test` and steps `port25-render`, `port25-apply`
      (client CIDR /24 to /32 only, on the command line), `port25-read`, `port25-delete` of
      `aws_ipi.yml`; offline tests. Run by the user on 2026-12-13 (`lsnsocle-c3`): install, `check-cluster`, day 2 (`gitops`, `check`),
      the measure (47.3% of the CPU requested, ADR-0010), the bind probe, the destroy, `teardown-check` 6 of 6 PASS, `cleanup`. Report:
      [2026-12-13-compact-run-c3.md](../reports/2026-12-13-compact-run-c3.md). **Left: the port 25 test**
      (`port25-apply` needs the client address, not given in time), which waits for the next compact cluster.
- [ ] T7 ODF and an `ObjectBucketClaim`, if T5 keeps ODF (lsn-operator WP-0009).
- [x] T3a Guards for the OKD day 2 (2026-12-12, offline): `gitops apply` refused on OKD, with a test; `check` expects the
      nodes of the shape and counts only schedulable ones; the installer's release image is recorded. The charts (T3) wait for
      the catalog listing of the OKD run (ADR-0010).
- [ ] T3b The OKD run, first action: `oc get packagemanifest -n openshift-marketplace` (read-only), recorded in ADR-0010.
- [ ] T9 CI hardening of `ee.yml` (lsn-security, follow-up of the signing change): the `ee` job holds the Quay password
  and runs unhashed `pip install`s. Pin them with hashes (`pip install --require-hashes -r ee/requirements-ci.txt`) or
  move the push into its own job that runs no pip.
- [ ] T10 (v0.12 backlog, lsn-security and helm-security, 2026-12-14) Close the root Application from the cluster side. A
      ValidatingAdmissionPolicy on `applications.argoproj.io` in the GitOps namespace: the La Suite root Application may carry only
      `spec.source.helm.valuesObject.application.vars`, with no `helm.parameters` and no other values. Threat: a user with update rights
      on Applications in that namespace who did not write the root can rewrite its values and, through them, the AppProject of the
      Suite. Until then the control is on the caller side: the `gitops` role renders only `application.vars` and its test fails on any
      other key, and the chart README states it as a precondition (accepted by helm-security for E1 v7). *(lsn-socle design, the policy
      after lsn-security's review; also the sibling check of the survival test on the next cluster)*
- [x] T11 (done 2026-12-28 on feat/root-chart-suite: chart `suite` 21.3.509 has exact destinations, the role refuses every pattern;
      v0.12 backlog, lsn-security round 8, 2026-12-18) Drop the residual of the destination pattern `lasuite-*`. The AppProject `lasuite` of `cluster-argocd`
      21.3.477 and 21.3.502 allows `lasuite-*`, which covers every namespace `lasuite-<x>`, also the ones that this role did not create or check (accepted for v0.11,
      user decision of 2026-12-17, ADR-0007). User decision of 2026-12-20 (confirmed to lsn-main): E1d is frozen and there will be no `cluster-argocd`
      release for La Suite; the La Suite root (the AppProject `lasuite`, its Applications and the guard, today `values-aoa-lasuite.yaml` of `cluster-argocd`)
      moves into the La Suite chart, renamed `suite` (continuation of `cluster-lasuite`, reviewed by helm-security). So this task waits for the first `suite`
      version (no date yet). When it exists: pin it, move the `gitops` role and `verify_charts.py` to it, accept only the exact destinations (the two Suite
      namespaces and the fixed operator ones) and refuse every pattern, remove the exception and its tests, and state it in ADR-0007. Requirements for `suite`
      go to helm-hachley through lsn-main once round 10 is pushed. *(lsn-socle, after the chart)*
- [ ] T12 (v0.12 backlog, lsn-security round 10, 2026-12-20) The should-fix items of round 10 not done in v0.11, each with its test or mutant:
      S2 walk up from `CACHE_ROOT`, `OUTPUT_ROOT` and the kubeconfig to `/` (each parent owned by the user or root, not group or world writable without
      the sticky bit; a kubeconfig of mode 0666 refused); S3 tools (`PYTHON`, `NAVIGATOR`) from the command line or absolute paths only, `override SHELL`;
      S4 the rendering judge also pins what 21.3.502 really renders (cluster resource whitelists, `sourceRepos`, child source keys, no `operation` or
      Replace/Force on a child, no object named like the root), or the role README says which of these is not a boundary; S5 the S3 endpoint from
      `socle_aws.region` only when the buckets are provisioned here, the `gitops_s3_*` names frozen, the local-name refusal without case; S6
      `socle_gitops.argocd_values` removed or its keys allow-listed; S7 the missing cases of the reviewer (a `HOME` with a line break, `LC_ALL` and
      `LC_CTYPE`, `NAVIGATOR` and `PYTHON`, the digest compared, links into `.gnupg`, `:ro` on every read-only mount, `XDG_RUNTIME_DIR` present, the
      Git work tree check); the nits (a bound on the YAML parse of `normalise-run.py`, the pinned image must hold `@sha256:`, `verify_charts.py` echoes
      no helm output, the user-site `.pth` of the real home as a residual). *(lsn-socle)*
- [ ] T13 (v0.12 backlog, user decisions of 2026-12-23 through lsn-main; lsn-security round 11, point 10) Guard the finalizer of the Suite from the
      cluster side. A cluster-scoped ValidatingAdmissionPolicy and its binding refuse removing `lasuite.startx.fr/finalizer` from a `Suite`, except for the
      service account of the operator and an admin group named at install. Threat: whoever can patch a `Suite` and drops the finalizer skips the clean-up
      of the operator. Design to agree in the plan with lsn-operator, then reviewed by lsn-security:
      - The two manifests live in lsn-operator, at a release tag; lsn-socle installs them through Argo CD. The hand-over format is agreed with
        lsn-operator: an Application on a path of the operator repository at that tag, or the La Suite chart `suite` (then with helm-hachley).
      - The source is pinned: `targetRevision` is the commit SHA of the release tag (the tag as a comment), and the role checks that the tag resolves to
        that SHA; selfHeal on.
      - The AppProject: no new glob destination. `clusterResourceWhitelist` matches a group and a kind, not a name, so the preferred form is a dedicated
        AppProject that whitelists only `ValidatingAdmissionPolicy` and `ValidatingAdmissionPolicyBinding` (group `admissionregistration.k8s.io`), takes
        only the operator repository at the release SHA as source, and has no namespace destination. Check what the Argo CD of the pinned GitOps operator
        offers first. Fallback, if it cannot be narrowed: enforcement by review. lsn-security decides between the two.
      - One inventory variable (name to agree, under `socle_gitops`) holds the admin group and feeds both the binding and the value of the operator; if the
        operator value is set elsewhere, the role compares the two and fails closed when they differ.
      - Tests: the rendering offline (the policy, the binding, the AppProject and its whitelist), the refusals (a tag that does not resolve to the SHA, an
        admin group that differs from the operator's, a whitelist wider than the two kinds); then a lab run by the user where a user outside the group
        cannot remove the finalizer and the operator still can. *(lsn-socle with lsn-operator; after an lsn-operator release that ships the manifests)*
- [ ] T14 (v0.12 backlog, lsn-security and lsn-main, round 11, 2026-12-25) Mutation tests that cannot reach the real tools. The make group runs test-make
      in a network namespace only, which leaves the Unix sockets reached by a path (the D-Bus of the user, the podman pause process) and the files of the
      host reachable, so MT8 and MT10, whose mutation sends the tests to the real podman, skopeo, aws or ansible-navigator, are left out by name. The
      notes of lsn-security for the design: an outer `unshare --map-root-user --mount --net`; stubs bind-mounted over `/usr/bin/podman`, `skopeo`, `aws`
      and `ansible-navigator`; a tmpfs over `/run/user/<uid>` and `/dev/shm`; then `setpriv` to uid 0 with no capabilities and `--no-new-privs`; show that
      podman as euid 0 fails closed (EACCES); keep the probe (loopback only, no bus, an empty runtime directory) and `RLIMIT_CORE` (0, 0). The `uid_rules`
      of the run refuse the nested `--map-user` form (uid_map `1000 0 1`, the keep-id case), so the design must pass them or state why a test may bypass
      them. Then MT8 and MT10 run again. *(lsn-socle; reviewed by lsn-security before any run)*
- [ ] T8 The compatibility page: the OKD and compact rows, with their dates.

## Done criteria

- Both clusters are built from the documented commands and pass `check` (scope `day2`).
- The list of OKD equivalents exists, with Keycloak and cert-manager tested on OKD.
- Inbound TCP on port 25 is shown with the client address preserved (MetalLB L2 or the cloud load
  balancer), or the reason it cannot be shown is recorded.

## Upstream contribution

None.

## Notes

- MetalLB L2 needs a bare-metal or vSphere network; a public cloud (AWS included) gives no ARP and no
  spare addresses in the node subnet. On AWS the NLB is tested instead, as on the single node.
- ODF is not available on a single node; the compact cluster is where the OBC option can be tested.
- The OKD installer and the OKD release image are not baked into the execution environment: the role
  fetches the installer of the pinned version, checked, into `~/.cache/lsn-socle/`.
