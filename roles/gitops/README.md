# Role `gitops`

Day 2 on OpenShift and OKD ([ADR-0007](../../docs/adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)):
lsn-socle bootstraps Argo CD and one root Application; Argo CD installs the operators and
`lsn-operator` from the charts of the [STARTX helm-repository](https://github.com/startxfr/helm-repository).

| `gitops_action` | What it does | Touches the cluster |
|---|---|---|
| `render` | Writes the AppProject and the root Application to `<output dir>/gitops/`. | no |
| `apply` | `render`, then installs the chart `cluster-argocd` (pinned), waits for Argo CD, creates the Secrets Argo CD must not carry from local `KEY=VALUE` files, applies the manifests, waits for every Application `Healthy` and `Synced`, then for the `SuitePlatform` `Available`. | yes |

- **Placeholders:** the chart repository, the root chart (`example-lasuite`), the chart versions and
  the values are marked `PLACEHOLDER` in [defaults/main.yml](defaults/main.yml) until the
  helm-repository session confirms them. `apply` refuses to run without a pinned root chart version.
- **Tracking:** the values of `cluster-argocd` must make Argo CD track by annotation, and the root
  Application is never named after an app (`docs`, `drive`, `messages`, `filescanner`) nor
  `<suite>-valkey-*`: the app charts set `app.kubernetes.io/instance`, the default tracking label.
  With both, the root Application prunes.
- **Secrets:** only paths in the environment file; the values are read on the controller and never
  logged. For example `lasuite-s3` from a file with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`.

All options: [meta/argument_specs.yml](meta/argument_specs.yml).
