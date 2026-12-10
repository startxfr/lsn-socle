# The environment file

An **environment file** describes one cluster for the playbooks of `startx.lasuite_socle`
([ADR-0002](adr/ADR-0002-ansible-collection-layout.md)). It is a YAML file of Ansible variables, given
with `-e @<file>.yml`. It lives **outside the collection**, in the repository of the person or the
customer, and it **holds no secret**: where a secret is needed it holds the **path** of a file
([ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md)).

> **Status: first keys.** This page covers what the role `tofu` reads today (WP-0001 T2). T4 adds the keys of
> the AWS target and of the installer, and this page then becomes the full reference. A key that is not
> listed here is not read yet.

The `socle_*` keys are the **contract between the environment file and the roles**. A role reads them
only through its own defaults, so the file never names a role. A role also has its own options (for the
`tofu` role, `tofu_*`); overriding one is optional and advanced, see [below](#role-options-advanced).

## Example

The values are placeholders. Replace them with yours.

```yaml
# lsnsocle-t1.yml
socle_cluster_name: lsnsocle-t1
socle_environment: lab
socle_target: targets/aws-ipi        # a root under extensions/tofu: planned (T4)
socle_state:
  bucket: example-lsn-socle-state    # the state bucket of the environment (ADR-0003)
  region: eu-north-1
```

Run one step of one root with the playbook `tofu` (a person runs it: plan and apply call the cloud and
the state backend):

```sh
ansible-playbook startx.lasuite_socle.tofu -e @lsnsocle-t1.yml -e tofu_action=plan
```

## The keys

| Key | Required | Meaning |
|---|---|---|
| `socle_cluster_name` | yes | The name of the cluster, a DNS label: lowercase letters, digits and hyphens, starting and ending with a letter or a digit, **63 characters at most**. It is in the DNS names of the cluster, in the tag `lsn-socle=<cluster>` of every resource of the run, in the default output directory and in the state key. The installer may shorten it in the infrastructure ID of the cloud; the exact limits of 4.22 are checked in T4. |
| `socle_environment` | yes | The name of the environment: an account, or a customer. It is given to the OpenTofu root as the variable `environment`. |
| `socle_target` | yes | The OpenTofu root to run, relative to `extensions/tofu`, for example `targets/aws-ipi`. The role fails on a root that does not exist. Today the only OpenTofu code is the offline test root of the repository; the first target is planned (T4). |
| `socle_output_dir` | no | Where the outputs of the cluster go. Default `~/.local/share/lsn-socle/clusters/<cluster>/`. **Refused inside a Git repository.** |
| `socle_state.bucket` | yes, with the `s3` backend | The S3 bucket that holds the OpenTofu state of the environment ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). |
| `socle_state.region` | yes, with the `s3` backend | The region of that bucket. |

## What the role does with them

| What | Value |
|---|---|
| Work directory | `<output dir>/tofu/`: a copy of `extensions/tofu`, where `tofu` runs. The installed collection is never written. |
| Variables of the root | written to `<work dir>/<target>/lsn-socle.auto.tfvars.json` (mode 600): `cluster_name`, `environment`, `tags`, plus `tofu_variables`. Every root declares these three and uses `tags` as the default tags of its provider. |
| State | key `<cluster>/<target name>.tfstate` in the bucket, native lock file, encrypted |
| Plan | `lsn-socle.tfplan`, its text `lsn-socle.tfplan.txt` and its SHA-256, in `<work dir>/<target>/` |
| Apply | `-e tofu_action=apply -e tofu_apply_sha256=<the value printed by the plan>`. Any other plan is refused, and the applied plan is removed. |
| Run tag | `lsn-socle=<cluster>` on every resource; the state bucket carries `lsn-socle-environment=<environment>` instead, since it outlives the runs |

In check mode (`--check`) the role validates its inputs and runs nothing.

## Role options (advanced)

The role `tofu` has options of its own, all optional, in
[roles/tofu/meta/argument_specs.yml](../roles/tofu/meta/argument_specs.yml). The most useful:

| Option | Default | Meaning |
|---|---|---|
| `tofu_action` | `plan` | `plan`, `apply` or `output` |
| `tofu_destroy` | `false` | with `plan`, write a destroy plan |
| `tofu_apply_sha256` | empty | the SHA-256 of the saved plan; required by `apply` |
| `tofu_variables` | `{}` | extra variables for the root, written to the variables file. **No secret.** |
| `tofu_tags` | `lsn-socle: <cluster>` | the tags of every resource |
| `tofu_backend` | `s3` | `s3` per ADR-0003; `local` only to bootstrap the state bucket |
| `tofu_state_key` | `<cluster>/<target name>.tfstate` | the state key |
| `tofu_min_version` | `1.10.0` | the oldest OpenTofu accepted |

## What an environment file never holds

- A cloud credential, a pull secret, an SSH key, a token, a kubeconfig or a password. Give the **path** of
  the file in `~/.config/lsn/secrets/`, not its content.
- A value that depends on a run and belongs to the outputs: those go to the output directory.

## Planned: the keys of T4

The AWS target and the installer will read more keys: the region and the base domain, the shape of the
cluster, the pinned OpenShift version, and the paths of the pull secret and of the SSH key
([WP-0001](wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T4). They are listed here when the roles read them.
