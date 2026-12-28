# Role `gitops`

Day 2 on OpenShift and OKD ([ADR-0007](../../docs/adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)):
lsn-socle bootstraps Argo CD and one root Application; Argo CD installs the operators and
`lsn-operator` from the charts of the [STARTX helm-repository](https://github.com/startxfr/helm-repository).

| `gitops_action` | What it does | Touches the cluster |
|---|---|---|
| `render` | Writes the rights of Argo CD (`argocd-rights.yaml`), the AppProject and the root Application to `<output dir>/gitops/`. | no |
| `apply` | `render`; then pull the pinned chart for `values-gitops.yaml`, the values file of both passes; **pass 1** of `cluster-argocd` with `operator.enabled`: the OpenShift GitOps operator in its own namespace (created by the role), Automatic, pinned (`gitops-1.22`, `v1.22.6`), no infra nodeSelector by default; wait for the CSV and the `ArgoCD` CRD; **pass 2** adds `argocd.enabled`: the `ArgoCD` instance, annotation tracking and the health checks of Application and Subscription (from `values-gitops.yaml`) and of SuitePlatform and Suite (from `examples/argocd-health.yaml` of the verified `suite` archive). It takes over the default `openshift-gitops` of the operator: the role sets the Helm ownership on it first, and refuses an instance that another release owns. So `helm uninstall lsn-socle-argocd` deletes that instance (and the Applications it runs stop being reconciled); the operator then recreates a default one without Helm ownership, and the next `apply` takes it over again. A GitOps Subscription that this release did not create is **adopted**: pass 1 installs no second one. Then the Secrets Argo CD must not carry, the manifests (the rights of Argo CD first, [ADR-0009](../../docs/adr/ADR-0009-argo-cd-rights-for-la-suite.md)), and the waits (each Application `Healthy`, and `Synced` or `OutOfSync` after a last sync that `Succeeded`, which is reported as a WARN with the list; `SuitePlatform` `Available`, and every `Suite` of the Suite namespace `Available` and `AppsReady`, none `Degraded`, read by the role itself). On a timeout, the step prints the sync, health and last operation of each Application not done. | yes |

- **Two passes:** Helm validates the `ArgoCD` kind before OLM has created its CRD, so the operator
  comes first (helm-hachley, 2026-12-10).
- **Root Application:** chart `suite` (since 2026-12-28; the root of `cluster-argocd` is refused), with `values-aoa-lasuite.yaml` and the ten
  `root.vars` (domain, platformNamespace, suiteNamespace, platformName, s3SecretName, s3Endpoint, argocdNamespace, cnpgSource, s3Region,
  bucketPrefix), all required and not empty. Its own AppProject `lsn-socle-root` scopes it alone: the chart defines `lasuite` for
  the other Applications, with exact destinations and one role for `system:cluster-admins`. Default `suite` version `21.3.509`, read from the
  index `/21`; its children read `stable`, so that version and the child versions it renders must stay there (`argocd_pins` of the
  helm-repository, or a newer default; docs/environment-file.md); `cluster-argocd` `21.3.513` for the two passes (the operator and the Suite release that the root
  installs are read from the chart before a run); `apply` refuses to run without pinned chart versions, and never moves a root of another chart
  (docs/environment-file.md, "Moving a root to chart suite"). `make test-gitops-chart` pulls that chart and renders both passes
  and the root as the role does: pass 2 changes nothing of pass 1 but adds the `ArgoCD`, and the root
  is the AppProject `lasuite` and 15 Applications, all in `openshift-gitops`.
- **Namespaces:** the role creates those of the Secrets before the root; the platform one gets the
  label `lasuite.startx.fr/platform=<platformName>`, as the chart and `lsn-operator` set it.
- **Tracking:** the values of `cluster-argocd` (`values-gitops.yaml`) must make Argo CD track by annotation, and the root
  Application is never named after an app (`docs`, `drive`, `messages`, `filescanner`) nor
  `<suite>-valkey-*`: the app charts set `app.kubernetes.io/instance`, the default tracking label.
  With both, the root Application prunes.
- **Secrets:** only paths in the environment file; the values are read on the controller and never
  logged. For example `lasuite-s3` from a file with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`.

All options: [meta/argument_specs.yml](meta/argument_specs.yml).

## Provenance of the charts ([ADR-0009](../../docs/adr/ADR-0009-argo-cd-rights-for-la-suite.md))

Before anything is applied, `apply` runs `files/verify_charts.py`: the chart of the two passes, the root chart and every chart
the root renders are pulled with `helm pull --verify` against a keyring that holds one key, the "Startx DevTeam" key of the
helm-repository (`files/startx-helm-repository.asc`, fingerprint pinned in `gitops_chart_key_fingerprint`), and any failure
stops the step. The verified archive is the one that Helm installs for both passes (`chart_ref` is that file, no repository, so no second download) and the one unpacked for the values file; `make test-gitops` fails if an install task names a repository again. It proves what is pinned at that moment, not a later re-sync: Argo CD
fetches without verifying, and the signature does not protect against a compromise of the machine that holds the key.

## The rights of Argo CD ([ADR-0009](../../docs/adr/ADR-0009-argo-cd-rights-for-la-suite.md))

The default ClusterRole of the OpenShift GitOps controller does not write what the La Suite charts create. `apply`
grants the rest, by kind:
- ClusterRole and ClusterRoleBinding `lsn-socle-argocd-lasuite` (`gitops_rights_cluster`): CRDs, validating webhook
  configurations, SCCs, SuitePlatforms;
- a Role and RoleBinding of the same name in `openshift-cluster-node-tuning-operator` (`gitops_rights_namespaced`):
  `tuneds`.

The La Suite namespaces get their rights from the label `argocd.argoproj.io/managed-by`, set by the root with the var
`argocdNamespace` that the role passes (`cluster-argocd` 21.3.471 and later; an older chart ignores it). All four objects carry
`app.kubernetes.io/managed-by: lsn-socle`:
`oc get clusterrole,clusterrolebinding,role,rolebinding -A -l app.kubernetes.io/managed-by=lsn-socle` lists them.

This is not a security boundary: the default ClusterRole already grants every verb on RBAC objects. The boundary is who
may change the chart source and the AppProject `lasuite`. `make test-gitops-chart` fails when a child chart renders an
object that nothing covers.

