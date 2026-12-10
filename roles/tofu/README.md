# Role `tofu`

Runs one OpenTofu root of the collection ([ADR-0002](../../docs/adr/ADR-0002-ansible-collection-layout.md)),
on the controller. Each call runs one step; a person runs each of them ([ADR-0004](../../docs/adr/ADR-0004-secrets-and-who-runs-what.md)).

| `tofu_action` | What it does |
|---|---|
| `plan` | `init`, then `plan` to a saved file, its text (`lsn-socle.tfplan.txt`) and its SHA-256. With `tofu_destroy: true`, a destroy plan. |
| `apply` | Applies the saved plan **only if** `tofu_apply_sha256` is its SHA-256, then removes it and shows the outputs. |
| `output` | The non-sensitive outputs, as the fact `tofu_outputs`. |
| `state-list` | Lists the resources in the state (read-only). |
| `unlock` | Removes a stale lock of the state, only with `tofu_unlock_id` and the same value in `tofu_unlock_confirm`. |

- The code is copied from `extensions/tofu/` into `<output dir>/tofu/` and runs there, so the
  installed collection stays read-only. The output directory (default
  `~/.local/share/lsn-socle/clusters/<cluster>/`) is refused inside a Git repository.
- Variables go to the root in `lsn-socle.auto.tfvars.json`: `cluster_name`, `environment`, `tags`,
  plus `tofu_variables`. Every root declares these three and uses `tags` as provider default tags.
- `tags` defaults to the run tag `lsn-socle=<cluster>`; the state bucket uses
  `lsn-socle-environment=<environment>` instead, since it outlives the runs.
- Backend `s3` ([ADR-0003](../../docs/adr/ADR-0003-opentofu-state-on-s3.md)): bucket and region from
  `socle_state`, key `<cluster>/<target>.tfstate`, native lock file, encryption. Backend `local` only
  bootstraps the state bucket.
- In check mode the role validates its inputs and runs nothing.

All options: [meta/argument_specs.yml](meta/argument_specs.yml).
