# Role `gitops`

Day 2 on OpenShift and OKD ([ADR-0007](../../docs/adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)):
lsn-socle bootstraps Argo CD and one root Application; Argo CD installs the operators and
`lsn-operator` from the charts of the [STARTX helm-repository](https://github.com/startxfr/helm-repository).

| `gitops_action` | What it does | Touches the cluster |
|---|---|---|
| `render` | Writes the AppProject and the root Application to `<output dir>/gitops/`. | no |
| `apply` | `render`; then **pass 1** of `cluster-argocd`: the OpenShift GitOps operator in its own namespace (created by the role), Automatic, pinned (`gitops-1.22`, `v1.22.6`), no infra nodeSelector by default; wait for the CSV and the `ArgoCD` CRD; **pass 2**: the `ArgoCD` instance (takes over the default `openshift-gitops`), tracking by annotation. A GitOps Subscription that this release did not create is **adopted**: pass 1 installs no second one. Then the Secrets Argo CD must not carry, the manifests, and the waits (Applications `Healthy` and `Synced`, `SuitePlatform` `Available`). | yes |

- **Two passes:** Helm validates the `ArgoCD` kind before OLM has created its CRD, so the operator
  comes first (helm-hachley, 2026-12-10).
- **Root Application:** `cluster-argocd` again, with `values-aoa-lasuite.yaml` and the parameters of
  the stack. Still `PLACEHOLDER` in [defaults/main.yml](defaults/main.yml): the chart version that ships
  those values, the keys of the parameters, and the tracking key. `apply` refuses to run without a
  pinned chart version.
- **Tracking:** the values of `cluster-argocd` must make Argo CD track by annotation, and the root
  Application is never named after an app (`docs`, `drive`, `messages`, `filescanner`) nor
  `<suite>-valkey-*`: the app charts set `app.kubernetes.io/instance`, the default tracking label.
  With both, the root Application prunes.
- **Secrets:** only paths in the environment file; the values are read on the controller and never
  logged. For example `lasuite-s3` from a file with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`.

All options: [meta/argument_specs.yml](meta/argument_specs.yml).
