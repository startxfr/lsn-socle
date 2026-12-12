# ADR-0009: The rights Argo CD needs for La Suite, granted by kind

- Status: proposed
- Date: 2026-12-11
- Deciders: lsn-socle, lsn-main (design approved 2026-12-11); the user (acceptance after the next real run)
- Related: [ADR-0007](ADR-0007-day-2-through-argo-cd-and-helm-repository.md), [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T5,
  the report [2026-12-11](../reports/2026-12-11-first-real-run-and-governance.md)

## Context and problem

On the first real run (lsnsocle-t1, OpenShift GitOps 1.22.6, `cluster-argocd` 21.3.467), Argo CD could not install
the OpenSearch operator. Errors such as `cannot patch resource "customresourcedefinitions" ... at the cluster scope`,
then `cannot create securitycontextconstraints (retried 10 times)`.

The default ClusterRole of the application controller reads everything. It writes only:
- OLM, RBAC, storage, machine and machine configuration objects, and a few `config`, `console`, `operator`
  and `user` objects;
- namespaces, configmaps and volumes.

It does not write CRDs, webhook configurations, SCCs, Deployments, Services, ServiceAccounts, cert-manager objects,
Tuned or La Suite objects. The lab SNO never failed only because a ClusterRoleBinding (`sa-admin-argocdctl-rb`) gives
that service account `cluster-admin`. The run went through only with the same workaround, by hand.

## Considered options

1. `cluster-admin` for the controller, as on the lab.
2. **By kind:** the role `gitops` grants the cluster-scoped kinds and the few namespaced kinds outside La Suite. The
   La Suite namespaces carry `argocd.argoproj.io/managed-by`, so that the GitOps operator gives the instance its
   rights there.
3. The role creates the La Suite namespaces itself and binds a role in them.

## Decision

Chosen option: 2.

1. **What the role `gitops` creates.** The role renders `argocd-rights.yaml` with the other manifests and applies it
   before the root Application. An Application whose first syncs are refused stays `Failed` after its 10 retries. The
   file holds:
   - the ClusterRole and ClusterRoleBinding `lsn-socle-argocd-lasuite`: `create, update, patch, delete` on
     `customresourcedefinitions`, `validatingwebhookconfigurations`, `securitycontextconstraints` and
     `suiteplatforms`;
   - a Role and RoleBinding of the same name in `openshift-cluster-node-tuning-operator`, for `tuneds` only. That
     namespace is not labelled: it belongs to OpenShift.

   All four carry `app.kubernetes.io/managed-by: lsn-socle`, so they can be found and removed with the day 2.
2. **The La Suite namespaces.** The root sets the label `argocd.argoproj.io/managed-by` on `opensearch-operator`, the
   platform namespace and the suite namespace. These are the namespaces where non-OLM objects are created. The value
   is `{{ .vars.argocdNamespace }}`, which the role passes. This needs a release of `cluster-argocd`
   (`values-aoa-lasuite.yaml`, asked on 2026-12-11): a child's values cannot be changed from the root without
   replacing its list and the revisions.
3. **Kinds, not names.** `create` cannot be restricted by `resourceNames`, and the names change with the charts (a new
   OpenSearch CRD).
4. **A coverage test.** `make test-gitops-chart` renders every child chart of the pinned root. It fails when an
   object is covered neither by the default ClusterRole, nor by these rights, nor by a `managed-by` namespace. The
   objects that wait for the label are listed in the test and count only while their namespace is not labelled.

Option 1 hides what the charts need. Option 3 gives the namespaces two owners, the role and Argo CD.

## Consequences

- Good: the real needs of La Suite are written down and tested. A chart that adds a kind fails CI, not a cluster.
- **Not a security boundary.** The default ClusterRole already grants every verb on `rbac.authorization.k8s.io`,
  including `bind` and `escalate`. So an Argo CD that a chart can drive can grant itself more, whatever this ClusterRole
  says. These rights limit accidental breadth. The boundary is who may change the chart source and the AppProject
  `lasuite`.
- **The trust anchor is the chart source** (lsn-security R2): write access to the helm-repository S3 bucket and its HTTPS
  index. Argo CD does not verify Helm provenance (`.prov`), and a chart uploaded again under the same version changes
  silently. Who holds write on that bucket is to be asked of lsn-main and helm-hachley.
  - **Done (2026-12-12):** every release of the helm-repository is signed (`helm package --sign`, key "Startx DevTeam",
    fingerprint pinned in the role). `apply` pulls the chart of the two passes, the root chart and every chart the root renders
    with `helm pull --verify` against a keyring that holds that one key, and refuses on any failure, before anything is
    applied; the verified archive is the one unpacked, never a second download. `make test-gitops-chart` does the same.
  - **What it does not prove:** the `.prov` protects against tampering with the bucket, not against a compromise of the
    release workstation, which holds the signing key. Argo CD itself still fetches without verifying, so the check proves
    what is pinned when `apply` runs, not a later re-sync, unless the bucket refuses overwrites (helm-security's item).
  - Longer term: OCI charts pinned by digest.
- The label is set by `cluster-argocd` 21.3.471 (published 2026-12-12, asked of helm-hachley through lsn-main, with the var
  `argocdNamespace`). Before it (21.3.467, the first real run), Deployments, Services, ServiceAccounts, cert-manager
  objects and the `Suite` of the La Suite namespaces were refused. `make test-gitops-chart` now requires every object to be
  covered, the three namespaces to carry the label, and fails on 21.3.467 with the 7 objects named.
- Follow-up:
  - re-test on the next cluster, with the user's go;
  - check there that the Role the GitOps operator creates in a `managed-by` namespace covers the cert-manager and La
    Suite kinds;
  - check that the `default` AppProject of `openshift-gitops` is neutralised (empty `sourceRepos`, or no destination) and
    that the `ArgoCD` resource has no permissive `rbac.policy.default` (lsn-security R3): otherwise anyone who can create an
    Application in the `default` project gets the controller's rights;
  - then accept this ADR.
