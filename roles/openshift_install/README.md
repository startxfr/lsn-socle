# Role `openshift_install`

Installs or destroys an OpenShift IPI cluster on AWS with a pinned `openshift-install`
([WP-0001](../../docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T4). One step per call; a person
runs `install` and `destroy` ([ADR-0004](../../docs/adr/ADR-0004-secrets-and-who-runs-what.md)).

| `openshift_install_action` | What it does | Calls a cloud |
|---|---|---|
| `install-config` | Writes `install-config.yaml` (mode 600) in `<output dir>/installer/`, from the environment file and the pull secret and SSH key **files**; keeps a copy `install-config.yaml.kept` in `<output dir>/` with the pull secret redacted. Refused if a cluster exists there. | no |
| `install` | Downloads the pinned installer (checked against the mirror's `sha256sum.txt`, cached in `~/.cache/lsn-socle/`), runs `create cluster`, keeps `metadata.json` next to the outputs. | yes |
| `destroy` | Runs `destroy cluster`, only with `openshift_install_confirm_destroy=<cluster>`. | yes |

- Shape: single node by default (1 control plane node, 0 workers, `m6i.4xlarge`, 250 GiB gp3
  6000 IOPS, as WP-0003 sized the lab); 3 and 0 give a compact cluster.
- Every AWS resource the installer creates gets the run tag `lsn-socle=<cluster>` (`userTags`); the
  installer adds `kubernetes.io/cluster/<infraID>=owned`.
- The pull secret and the installer output (which prints the kubeadmin password) are handled with
  `no_log`. The kubeconfig and the password stay in `<output dir>/installer/auth/`.

All options: [meta/argument_specs.yml](meta/argument_specs.yml).
