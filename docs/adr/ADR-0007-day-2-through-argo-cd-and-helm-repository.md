# ADR-0007: Day 2 through Argo CD and the STARTX helm-repository

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-10, relayed by lsn-main)
- Related: [ADR-0002](ADR-0002-ansible-collection-layout.md), [ADR-0005](ADR-0005-openshift-baseline-from-lsn-startx-context.md),
  [ADR-0006](ADR-0006-execution-environment-and-ansible-navigator.md), [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md),
  [startxfr/helm-repository](https://github.com/startxfr/helm-repository) ([docs](https://helm-repository.readthedocs.io/))

## Context and problem

Once a cluster exists, the suite needs its prerequisites (cert-manager, CloudNativePG, a Keycloak
operator, the OpenSearch operator with its SCC and Tuned profile) and then `lsn-operator`. WP-0001
planned a `prerequisites` role that installs each operator from Ansible. STARTX already maintains
Helm charts that install cluster operators through Argo CD, in its own helm-repository, and can add
the missing ones there. Installing day-2 content once from Ansible leaves nothing to keep it in the
declared state afterwards.

## Considered options

1. The `prerequisites` role installs every operator with `kubernetes.core` (the WP-0001 plan).
2. lsn-socle bootstraps Argo CD, and Argo CD installs every operator from the charts of the STARTX
   helm-repository, then `lsn-operator`.
3. `lsn-operator` installs its own dependencies. Rejected: the operator reports `ProviderMissing`
   and never installs them, by design.

## Decision

Chosen option 2.

- **Scope:** OpenShift and OKD. On managed Kubernetes the path stays `lsn-operator`'s `install.yaml`
  plus upstream charts, to revisit when the first Kubernetes target comes.
- **lsn-socle's part, in Ansible with `kubernetes.core`, in the EE** (role `gitops`, replacing the
  planned `prerequisites` role):
  1. install the chart `cluster-argocd`, pinned, in **two passes**, because Helm validates the
     `ArgoCD` kind before OLM has created its CRD (helm-hachley, 2026-12-10):
     - both passes install `values-lasuite-gitops.yaml`, a values file shipped in the pinned chart,
       with one more switch each (`operator.enabled`, then also `argocd.enabled`); the chart's own
       defaults are never used, as they render another OperatorGroup, a `ConsolePlugin` and the
       `Namespace` `openshift-gitops` that pass 2 would remove (found by rendering 21.3.438);
     - pass 1: the OpenShift GitOps operator, `Automatic`, channel `gitops-1.22`, `startingCSV`
       `openshift-gitops-operator.v1.22.6`, in its own namespace `openshift-gitops-operator`
       (created by the role: the chart does not; never `openshift-operators`, where it would share an
       InstallPlan with a Manual Subscription), without the infra nodeSelector of the chart's default
       (`config.infra: false`, an environment setting; a cluster without infra nodes, SNO or compact,
       would leave the operator Pending); then wait for the CSV `Succeeded` and the CRD;
     - pass 2: the `ArgoCD` instance, which takes over the default `openshift-gitops` created by the
       operator (tracking by annotation, the Lua health checks of `Application`, `Subscription`,
       `SuitePlatform` and `Suite`); Helm installs over an object only when it carries the ownership of
       the release, so the role first sets the Helm label and annotations on that instance, and refuses
       an instance that another release owns; the role pulls the chart to pass the values file, as
       `helm -f` cannot read a file inside a chart package;
     - a cluster that already has a GitOps operator Subscription that this release did not create
       (the STARTX lab has one) keeps it: the role **adopts** it and pass 1 installs no second
       Subscription for the same package;
  2. create the Secrets that Argo CD must never carry: the S3 Secret `lasuite-s3` from the local
     files of [ADR-0004](ADR-0004-secrets-and-who-runs-what.md), and repository credentials if any,
     with their namespaces; the platform namespace gets the label
     `lasuite.startx.fr/platform=<platformName>`, as the chart and `lsn-operator` set it, and the
     Applications adopt these namespaces;
  3. apply one `AppProject` `lsn-socle-root`, which scopes the root `Application` alone (the chart
     defines the AppProject `lasuite` of all the other Applications, in `openshift-gitops`), and the
     root `Application`: the chart `cluster-argocd` again, at the pinned version that ships
     `values-aoa-lasuite.yaml`, with that value file and six `application.vars`: `domain`,
     `platformNamespace`, `suiteNamespace`, `platformName`, `s3SecretName`, `cnpgSource`
     (`certified-operators`, `community-operators` on OKD);
  4. wait for health: every `Application` `Healthy`, then the `SuitePlatform` `Available`.
- **Charts** (helm-repository, GPL-3.0, written by the user's helm-repository session, not by
  lsn-socle), from its release index `https://sx-helm-repository-prod.s3.eu-west-3.amazonaws.com/21` (the repository of the line 21: `stable` keeps only the two latest versions of each chart since 2026-12-17 and 21.3.477 was dropped from it, `/21` never loses a version, with the `.tgz` and the `.prov` of each):
  the existing `cluster-argocd`, `cluster-certmanager`, `cluster-cloudnativedb` and `cluster-rhbk`;
  new ones: `cluster-opensearch` (operator, SCC `lsn-opensearch`, Tuned profile), `cluster-lasuite`
  (the `CatalogSource` and `Subscription` of `lsn-operator`, optionally a `SuitePlatform` and a
  `Suite`, with health checks), and `values-aoa-lasuite.yaml` in `cluster-argocd`. Sources are
  `chart:` references at exact versions, never moving Git branches.
- **Versions:** OLM `Subscription`s with `installPlanApproval: Automatic` and a `startingCSV`; the
  `CatalogSource` of `lsn-operator` is pinned by digest, which fixes its version.
- **Licence:** the GPL charts are consumed at run time; their templates are never copied into
  lsn-socle, whose code stays MIT.
- **Versions from 2026-12-28** (helm-repository, signed): the La Suite root moved from `cluster-argocd` to chart `suite`. The role installs
  `cluster-argocd` 21.3.513 for the two passes (`values-gitops.yaml`; its `values-aoa-lasuite.yaml` is a tombstone) and the root from `suite` 21.3.509
  (`values-aoa-lasuite.yaml`, the ten variables under `root.vars`, all required). The health checks of the `Suite` and the `SuitePlatform` come from the
  verified `suite` archive into pass 2, and the final wait reads those objects itself. The AppProject `lasuite` of `suite` has exact destinations, so the
  residual of the pattern `lasuite-*` below is closed: the role refuses that pattern now. A root of `cluster-argocd` on a cluster is never moved by the
  role: the owner moves it by hand (`docs/environment-file.md`, "Moving a root to chart suite"). The root comes from the index `/21`, but its
  children read `stable`: the `suite` version and the child versions it renders must stay there (`argocd_pins` of the helm-repository,
  or a newer default), or the children fail closed.
- **Versions before 2026-12-28** (helm-repository, signed): `cluster-argocd` 21.3.502, the default of the role from 2026-12-18 (21.3.477, the default of 2026-12-16, was dropped from
  the `stable` index on 2026-12-17): each Application of its La Suite root is frozen whole by the chart (only `application.vars` and the order are free) and
  `s3Endpoint` is a required variable (derived by the role from the object storage that it provisions, or `socle_gitops.s3_endpoint` for another store; the two may
  not differ). Its AppProject `lasuite` has one role (group `system:cluster-admins` only) and still allows the namespace pattern `lasuite-*` (read in 21.3.502, as
  in 21.3.477); the versions of the operator and of the Suite are read from the chart before a run.
  **Residual accepted for v0.11** (user decision of 2026-12-17, lsn-security round 7): the role accepts that pattern only as a destination namespace of the
  AppProject named `lasuite`, so it covers every namespace `lasuite-<x>`, also the ones that this role did not create or check; an exact list is asked of the
  chart for a later version. Before it, `cluster-argocd` 21.3.474, the default of 2026-12-13 (the version of the first run): its root installs `lsn-operator` v0.10.0 (catalog `@sha256:5154782b…`) and the Suite release 2027.1.0-alpha.12,
  `cluster-lasuite` 21.3.474 inside. Before it 21.3.473 (same operator, Suite alpha.11) and
  21.3.471 of 2026-12-12 (it labels the La Suite namespaces `argocd.argoproj.io/managed-by` and fixes the SCC of `cluster-opensearch`,
  after the first real run; before it 21.3.467 of 2026-12-11, 21.3.440 with `lsn-operator` v0.8.0, and 21.3.438, the same content as the
  21.3.430 that was planned and never tagged). Inside its root, `cluster-lasuite` 21.3.467 installs
  `lsn-operator` v0.8.1; `cluster-opensearch`
  stays at 21.3.430 and the other charts at 21.3.418. The role never overrides the version of one
  Application of the root: a new `lsn-operator` comes with a new `cluster-argocd` release, and the
  role moves its default to it in one commit. `make test-gitops-chart` renders both passes and the
  root with the pinned chart. The root renders 16 objects, all in `openshift-gitops`: the AppProject
  `lasuite` and Applications only, so `lsn-socle-root` allows only those two kinds in that namespace.
  Optional `application.vars` `s3Endpoint`, `s3Region`, `bucketPrefix` (buckets `<prefix>-docs`,
  `-drive`, `-messages`) come from the `suite_s3` settings of the target, else from `socle_gitops`.
- **The `check` role stays:** read-only checks of the cluster against `lsn-operator`'s
  compatibility matrix, after the bootstrap.

## Consequences

- Good: the day-2 state is declared once and kept by Argo CD; the same charts serve other STARTX
  clusters.
- Good: lsn-socle keeps only the bootstrap and the secrets; no operator YAML lives here.
- Bad: two more moving parts (Argo CD, helm-repository) and a dependency on charts lsn-socle does
  not write.
- Pruning (answered by lsn-operator, 2026-12-10): the operator never copies labels or annotations
  from its custom resources; each child gets a label set built by the operator and a controller
  `ownerReference`. The real collision is elsewhere: the app charts set
  `app.kubernetes.io/instance`, the default tracking label of Argo CD, to `docs`, `drive`, `messages`
  and `filescanner`. Rule: Argo CD tracks by **annotation** (`trackingMethod`, a `cluster-argocd`
  value set in the lasuite values), and no `Application` is named after an app resource or
  `<suite>-valkey-*`. With both, the root `Application` may prune; the role refuses a root name that
  breaks the rule.
- Amends: [ADR-0002](ADR-0002-ansible-collection-layout.md) (the roles: `gitops` instead of
  `prerequisites`); [ADR-0005](ADR-0005-openshift-baseline-from-lsn-startx-context.md) (moves 1 to 3
  go to helm-repository charts instead of an lsn-socle role; move 4 stays, the `check` role; move 5
  is done, module `suite_s3`); WP-0001 T5 and T6.
