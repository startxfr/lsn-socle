# The environment file

An **environment file** describes one cluster for the playbooks of `startx.lasuite_socle`
([ADR-0002](adr/ADR-0002-ansible-collection-layout.md)). It is a YAML file of Ansible variables, given
to `make run` as `ENV=<file>.yml`. It lives **outside the collection**, in the repository of the person or the
customer, and it **holds no secret**: where a secret is needed it holds the **path** of a file
([ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md)).

> **Status.** This page covers what the roles and playbooks read today: the role `tofu`, the state bucket,
> the DNS zone, the `aws_ipi` target with the role `openshift_install`, and day 2 through Argo CD with the role
> `gitops` (WP-0001 T2 to T5). All of that code is written and tested offline; **nothing has been run against AWS or a
> cluster yet**. The keys of the `check` step (T6) are added when that role exists. A key that is not listed here is not read.
> A commented file to copy: [examples/environment.yml.example](../examples/environment.yml.example).

The `socle_*` keys are the **contract between the environment file and the roles**. A role reads them
only through its own defaults, so the file never names a role. A role also has its own options (for the
`tofu` role, `tofu_*`); overriding one is optional and advanced, see [below](#role-options-advanced).

## Example

The values are placeholders. Replace them with yours. This is the file of one environment (an account, a state
bucket, a DNS zone) and of one cluster in it.

```yaml
# lsnsocle-t1.yml
socle_environment: lab
socle_aws:
  account_id: "123456789012"         # the AWS account of the environment
  region: eu-north-1                 # the region of the clusters
socle_state:                         # the state bucket of the environment (ADR-0003)
  bucket: example-lsn-socle-state-lab
  region: eu-north-1
  # kms_key_arn: ""                  # empty: SSE-S3
socle_dns:                           # the public zone of the environment
  base_domain: socle.example.org
  # parent_zone_id: ""               # the parent zone, if it is in this account

socle_cluster_name: lsnsocle-t1      # a DNS label: the cluster is lsnsocle-t1.socle.example.org
socle_openshift:
  version: 4.22.24                   # pinned
  # instance_type: m6i.4xlarge       # the defaults make a single node
socle_secrets:                       # paths only, never the content
  pull_secret: ~/.config/lsn/secrets/pull-secret.json
  ssh_public_key: ~/.config/lsn/secrets/lsn-socle-ssh.pub
socle_suite_s3:                      # the external S3 of the suite (optional)
  sets:
    suite:
      bucket_prefix: example-lsnsocle-t1   # buckets <prefix>-docs, -drive, -messages
  force_destroy: true                # a throwaway run: the teardown may delete non-empty buckets
socle_gitops:                        # day 2 through Argo CD (optional)
  argocd_chart_version: "x.y.z"      # to confirm with the helm-repository session
  secrets:
    - name: lasuite-s3
      namespace: lasuite-dev
      env_file: ~/.config/lsn/secrets/lsnsocle-t1-s3.env   # KEY=VALUE lines, never the content here
  suiteplatform:
    name: dev                        # cluster-scoped: no namespace
```

Day 2 adds a block `socle_gitops` ([below](#day-2-argo-cd)). A person runs a step with `make run` (it calls the cloud,
so never an automated session):

```sh
make run PLAYBOOK=aws_ipi ENV=~/lsn/lsnsocle-t1.yml STEP=plan
```

See [How a playbook runs](#how-a-playbook-runs) and [The steps](#the-steps).

## The keys

### The environment

| Key | Required | Meaning |
|---|---|---|
| `socle_environment` | yes | The name of the environment: an account, or a customer. A DNS label. It is given to the OpenTofu roots as the variable `environment`, and names the default output directory of the environment. |
| `socle_aws.account_id` | yes, for every AWS root | The AWS account of the environment, as a quoted string. The OpenTofu provider **refuses any other account**, so a run with the wrong credentials stops before it creates anything. |
| `socle_aws.region` | yes, for `aws_ipi` | The region of the clusters and of their suite buckets. For the DNS zone it defaults to `socle_state.region`. |
| `socle_state.bucket` | yes, with the `s3` backend | The S3 bucket that holds the OpenTofu state of the environment ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). |
| `socle_state.region` | yes, with the `s3` backend | The region of that bucket. |
| `socle_state.kms_key_arn` | no | The KMS key that encrypts the state bucket. Empty: SSE-S3. |
| `socle_state.output_dir` | no | Where the bootstrap of the state bucket and the DNS zone keep their work directory and local state. Default `~/.local/share/lsn-socle/environments/<environment>/`. **Refused inside a Git repository.** |
| `socle_dns.base_domain` | yes, for `dns_zone` and `aws_ipi` | The public Route 53 zone of the environment, the base domain of its clusters: a cluster is `<cluster>.<base_domain>` and its apps are under `apps.<cluster>.<base_domain>`. The playbook `dns_zone` creates the zone; `aws_ipi` fails at plan time if it does not exist. |
| `socle_dns.parent_zone_id` | no | The Route 53 ID of the parent zone, **if it is in the same account**: OpenTofu then creates the NS delegation. Without it, a person adds the name servers (step `output` of `dns_zone`) as NS records in the parent zone. |

### The cluster

| Key | Required | Meaning |
|---|---|---|
| `socle_cluster_name` | yes, for a cluster | The name of the cluster, a DNS label: lowercase letters, digits and hyphens, starting and ending with a letter or a digit, **63 characters at most**. It is in the DNS names of the cluster, in the tag `lsn-socle=<cluster>` of every resource of the run, in the default output directory and in the state key. The installer may shorten it in the infrastructure ID of the cloud; keep it short. |
| `socle_target` | for the playbook `tofu` | The OpenTofu root to run, relative to `extensions/tofu`, such as `targets/aws-ipi`. The target playbooks set it themselves. |
| `socle_output_dir` | no | Where the outputs of the cluster go. Default `~/.local/share/lsn-socle/clusters/<cluster>/`. **Refused inside a Git repository**, and it must stay under `~/.local/share/lsn-socle` ([below](#how-a-playbook-runs)). |
| `socle_openshift.version` | yes, for `aws_ipi` | The OpenShift version, **pinned**, such as `4.22.24`. It selects the `openshift-install` that the role downloads (checked against the SHA-256 of the mirror) and the release that the cluster gets. |
| `socle_openshift.instance_type` | no | The AWS instance type of the control plane nodes. Default `m6i.4xlarge`. |
| `socle_openshift.control_plane_replicas` | no | Default `1`, a single node. `3` gives a compact cluster ([WP-0002](wp/WP-0002-okd-sno-and-compact-cluster.md)). |
| `socle_openshift.compute_replicas` | no | Default `0`: the control plane node also runs the workloads. |
| `socle_openshift.compute_instance_type` | no | The instance type of the workers. Default: `instance_type`. |
| `socle_openshift.root_volume` | no | `{size, type, iops}` of the root volume. Default `{size: 250, type: gp3, iops: 6000}`. |
| `socle_openshift.machine_network` | no | The CIDR of the machine network. Default `10.0.0.0/16`. The network type is `OVNKubernetes`. |

### The inputs that are files

| Key | Required | Meaning |
|---|---|---|
| `socle_secrets.pull_secret` | no | The **path** of the Red Hat pull secret. Default `~/.config/lsn/secrets/pull-secret.json`. The role reads the file; the content is never in the environment file, in a log or in the repository. |
| `socle_secrets.ssh_public_key` | no | The **path** of the SSH public key that goes in `install-config.yaml`. Default `~/.config/lsn/secrets/lsn-socle-ssh.pub`. |

A leading `~` in these paths is the **home of the host**, also inside the execution environment
([How a playbook runs](#how-a-playbook-runs)).

### The suite buckets

An optional external S3 for the suite, created with the cluster by the root `targets/aws-ipi`.

| Key | Required | Meaning |
|---|---|---|
| `socle_suite_s3.sets.<name>.bucket_prefix` | yes, per set | The prefix of the buckets of the set. The set gets one bucket per app, `<prefix>-docs`, `<prefix>-drive` and `<prefix>-messages`, and one IAM user. |
| `socle_suite_s3.sets.<name>.cors_origins` | no | The origins allowed for the browser uploads. Default `https://*.apps.<cluster>.<base_domain>`. |
| `socle_suite_s3.sets.<name>.apps` | no | The apps that get a bucket. Default `[docs, drive, messages]`. |
| `socle_suite_s3.force_destroy` | no | Default `false`. `true` lets the teardown delete non-empty buckets and an IAM user that has access keys: for a **throwaway** run only. |

The access key of the IAM user is **not** created by OpenTofu (it would end up in the state): create it by hand and keep
it in `~/.config/lsn/secrets/` ([ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md)). Without `sets`, no bucket is created.

### Day 2 (Argo CD)

Day 2 on OpenShift and OKD goes through the role `gitops`
([ADR-0007](adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)): `lsn-socle` installs Argo CD and one root
`Application`, and Argo CD installs the operators and `lsn-operator` from the charts of the STARTX helm-repository.
The block `socle_gitops` is optional for the other playbooks. **Values marked *to confirm* are not final**: they wait for the
helm-repository session, and the step `gitops` refuses to run without a pinned chart version.

| Key | Required | Meaning |
|---|---|---|
| `socle_gitops.argocd_chart_version` | yes, for `gitops` | The version of the chart `cluster-argocd` that ships `values-aoa-lasuite.yaml`. Pinned, never a moving branch. *To confirm with the helm-repository session.* |
| `socle_gitops.chart_repo_url` | no | The release index of the helm-repository. Default `https://sx-helm-repository-prod.s3.eu-west-3.amazonaws.com/stable`. |
| `socle_gitops.operator_channel`, `operator_version` | no | The OpenShift GitOps operator, pinned. Defaults `gitops-1.22` and `v1.22.6` (starting CSV `openshift-gitops-operator.v1.22.6`, approval Automatic). It runs in the namespace `openshift-gitops-operator`, which the role creates. |
| `socle_gitops.operator_infra_nodes` | no | Default `false`. `true` only on a cluster with infra nodes: on a single node or a compact cluster the operator would stay `Pending`. |
| `socle_gitops.argocd_values` | no | More values for `cluster-argocd`, merged last into both passes. |
| `socle_gitops.root_chart` | no | The chart of the root `Application`. Default `cluster-argocd`, with the "app of apps" values of the suite. |
| `socle_gitops.root_chart_version` | no | Default: `argocd_chart_version`. |
| `socle_gitops.root_value_files` | no | Default `[values-aoa-lasuite.yaml]`. |
| `socle_gitops.root_values` | no | The parameters of the stack (the domain, the namespaces, the name of the S3 Secret, the name of the `SuitePlatform`). *The keys are to confirm with the helm-repository session.* |
| `socle_gitops.secrets` | no | The Secrets that Argo CD must never carry: a list of `{name, namespace, env_file}`. `env_file` is the **path** of a file of `KEY=VALUE` lines (blank lines and `#` comments are skipped, a value may contain `=`); its content is read on the controller and never logged. For example `lasuite-s3`, from `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. |
| `socle_gitops.suiteplatform.name` | no | The `SuitePlatform` to wait for at the end. It is **cluster-scoped, so it has no namespace**. Empty: no wait. |
| `socle_kubeconfig` | no | The **path** of the admin kubeconfig. Default `<output dir>/installer/auth/kubeconfig`, which `aws_ipi` `install` wrote. Set it for a cluster that `aws_ipi` did not install, with `PLAYBOOK=gitops`. |

What the step `gitops` does, in two passes (helm checks the `ArgoCD` kind before the operator has created it, so the
operator comes first):

1. **Pass 1:** the chart `cluster-argocd` installs the GitOps operator and waits for it. A GitOps `Subscription` that this
   run did not make is **adopted**: no second one is created.
2. **Pass 2:** the `ArgoCD` instance, which takes over the default `openshift-gitops`, with tracking by annotation.
3. The Secrets from `socle_gitops.secrets`, then the `AppProject` `lasuite` and the root `Application` `lsn-socle-root`.
4. It waits until every `Application` is `Healthy` and `Synced`, then the `SuitePlatform` is `Available`.

The root `Application` prunes. For that to be safe, Argo CD tracks by annotation (the app charts already use the
label `app.kubernetes.io/instance`), and no `Application` takes the name of an app (`docs`, `drive`, `messages`,
`filescanner`) or `<suite>-valkey-*`: the role refuses such a name. Only the names and defaults above are options: the
operator namespace and the Argo CD instance (`openshift-gitops`) are fixed.

## How a playbook runs

Every playbook runs through **ansible-navigator, in the execution environment** (EE) of the collection, with one
command ([ADR-0006](adr/ADR-0006-execution-environment-and-ansible-navigator.md)):

```sh
make run PLAYBOOK=<state_bucket|dns_zone|aws_ipi|tofu> ENV=<environment file> STEP=<step> [SHA=<plan sha256>] [EXTRA='-e key=value']
```

`ENV` is the environment file, `STEP` is `socle_step`, `SHA` is `tofu_apply_sha256` and `EXTRA` adds options.
What `make run` does for you:

- It mounts, **at the same absolute paths** as on the host, so that every printed path stays valid: the environment
  file (read-only), `~/.config/lsn/secrets/` (read-only, when it exists), and `~/.local/share/lsn-socle/`
  (outputs) and `~/.cache/lsn-socle/` (installer cache), read-write.
- **AWS credentials come from a profile.** `~/.aws/` is mounted read-only at its host path and also at `/root/.aws`
  (the home inside the container, where the SSO token cache is looked up), with `AWS_CONFIG_FILE` and
  `AWS_SHARED_CREDENTIALS_FILE` set to the host files. Select the profile with `AWS_PROFILE` (and `AWS_REGION`) on the host.
  **Credentials given only as environment variables are not passed into the container.** For an SSO profile, run
  `aws sso login --profile <profile>` on the host first: a read-only mount cannot refresh a token, and `make run` checks
  the profile on the host before it starts (it skips that check with `EXTRA='--check'`).
- It passes the host home as `LSN_SOCLE_HOME`: a **leading `~` in a path of the file means the host home**, so
  `~/.config/lsn/secrets/pull-secret.json` is the file on your machine.
- It **refuses an output directory inside a Git repository**, and the roles refuse one outside
  `~/.local/share/lsn-socle`, whose files would be lost with the container.

The image comes from `make ee-build` (a change of a role needs a rebuild) or from `quay.io/startx_lsn/lsn-socle-ee`
once published (Quay is not configured yet); `make ee-check` prints its tool versions and ends with
`AWS profile mounts: ok` when a profile is seen inside the image. The host needs only podman, ansible-navigator and
ansible-builder.

## The steps

A **target playbook** runs one step per run, chosen with `STEP` (the variable `socle_step`). It is not a key of
the environment file, and there are no tags: a run without a step would run every step. `make run` plans and
applies only what a person asks for.

| Playbook | Steps | What it needs from the file |
|---|---|---|
| `state_bucket` | `bootstrap-plan`, `bootstrap-apply`, `migrate`, then `plan`, `apply`, `output` for later changes | `socle_environment`, `socle_aws.account_id`, `socle_state.bucket`, `socle_state.region` (the environment is the cluster name of that run, so `socle_cluster_name` is not needed) |
| `dns_zone` | `plan`, `apply`, `output` | `socle_environment`, `socle_state.*`, `socle_aws.account_id`, `socle_dns.base_domain` |
| `aws_ipi` | `plan`, `apply`, `output`, `install-config`, `install`, `destroy-cluster`, `destroy-plan`, `destroy-apply` | `socle_cluster_name`, `socle_environment`, `socle_aws.account_id` and `region`, `socle_dns.base_domain`, `socle_openshift.version`, `socle_state.*` |
| `gitops` | `render`, `apply` | `socle_cluster_name`, `socle_environment`, `socle_gitops.*`. For a cluster that `aws_ipi` did not install, `socle_kubeconfig` |
| `aws_ipi` `check` | planned (T6) | |
| `tofu` | `plan`, `apply`, `output` of one root named by `socle_target` (`EXTRA='-e socle_target=targets/aws-ipi'`) | the keys of that root |

The steps of `aws_ipi`, in the order of a run:

| Step | Calls a cloud | What it does |
|---|---|---|
| `plan` | yes | OpenTofu root `targets/aws-ipi`: checks that the DNS zone exists and plans the suite buckets. Writes the plan file, its text and its SHA-256. **Read the text.** |
| `apply` | yes | Applies **that saved plan only**: `SHA=<the value the plan printed>`. Any other plan is refused. |
| `output` | reads the state in the bucket | The non-sensitive outputs: the apps domain, the buckets, the IAM users. |
| `install-config` | no | Writes `install-config.yaml` (mode 600) in `<output dir>/installer/`, from the file and the **files** of the pull secret and the SSH key. Read it before the next step. |
| `install` | yes | Downloads the pinned `openshift-install`, runs `create cluster` (about 40 to 60 minutes). The kubeconfig and the `kubeadmin` password stay in `<output dir>/installer/auth/`. |
| `gitops-render` | no | Writes the `AppProject` and the root `Application` in `<output dir>/gitops/`, for a person to read. Calls no cluster. |
| `gitops` | yes | Day 2 through Argo CD ([below](#day-2-argo-cd)). Needs the kubeconfig that `install` wrote. |
| `destroy-cluster` | yes | `openshift-install destroy cluster`. Runs only with `EXTRA='-e openshift_install_confirm_destroy=<cluster>'`, typed by the person. |
| `destroy-plan`, `destroy-apply` | yes | Remove the OpenTofu resources of the run, after the cluster is gone: the plan, then `SHA=<sha256>` to apply it. |

**Order of a first run:** the state bucket (once per environment) → `dns_zone` (once per environment; then the
NS records in the parent zone, unless `parent_zone_id` was given) → `aws_ipi`: `plan`, `apply`, `install-config`, `install`, then `gitops-render` and `gitops`. The teardown
runs in the reverse order. The state bucket and the DNS zone outlive the runs; they carry the tag
`lsn-socle-environment=<environment>`, and everything else the tag `lsn-socle=<cluster>`.

The procedure of the state bucket is in
[extensions/tofu/targets/state-bucket/README.md](../extensions/tofu/targets/state-bucket/README.md).
**Status of all of it: code done, not run yet.**

## What the roles do with the keys

| What | Value |
|---|---|
| Work directory | `<output dir>/tofu/`: a copy of `extensions/tofu`, where `tofu` runs. The installed collection is never written. |
| Variables of the root | written to `<work dir>/<target>/lsn-socle.auto.tfvars.json` (mode 600): `cluster_name`, `environment`, `tags`, plus the variables that the playbook gives. Every root declares these three and uses `tags` as the default tags of its provider. |
| Backend | the role writes the backend block itself, `lsn-socle-backend.tf` in the work directory, from `socle_state` ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). Roots declare none. |
| State | key `<cluster>/<target name>.tfstate` in the bucket (the DNS zone: `environment/dns-zone.tfstate`), native lock file, encrypted |
| Plan | `lsn-socle.tfplan`, its text `lsn-socle.tfplan.txt` and its SHA-256, in `<work dir>/<target>/` |
| Installer | `<output dir>/installer/`: `install-config.yaml` (and a copy `install-config.yaml.kept`), `metadata.json`, `auth/` |
| Run tag | `lsn-socle=<cluster>` on every resource, also on those of the installer (`userTags`); the state bucket and the DNS zone carry `lsn-socle-environment=<environment>` instead, since they outlive the runs |

In check mode (`--check`, through `EXTRA='--check'`) the roles validate their inputs and run nothing.

## Role options (advanced)

The roles have options of their own, all optional:
[roles/tofu/meta/argument_specs.yml](../roles/tofu/meta/argument_specs.yml) and
[roles/openshift_install/meta/argument_specs.yml](../roles/openshift_install/meta/argument_specs.yml) and
[roles/gitops/meta/argument_specs.yml](../roles/gitops/meta/argument_specs.yml). The most useful, for
the role `tofu`:

| Option | Default | Meaning |
|---|---|---|
| `tofu_action` | `plan` | `plan`, `apply` or `output`; the playbooks set it from `STEP` |
| `tofu_destroy` | `false` | with `plan`, write a destroy plan |
| `tofu_apply_sha256` | empty | the SHA-256 of the saved plan; required by `apply` (`SHA=` of `make run`) |
| `tofu_variables` | `{}` | extra variables for the root, written to the variables file. **No secret.** |
| `tofu_tags` | `lsn-socle: <cluster>` | the tags of every resource |
| `tofu_backend` | `s3` | `s3` per ADR-0003; `local` only to bootstrap the state bucket |
| `tofu_state_key` | `<cluster>/<target name>.tfstate` | the state key |
| `tofu_min_version` | `1.10.0` | the oldest OpenTofu accepted |

## What an environment file never holds

- A cloud credential, a pull secret, an SSH key, a token, a kubeconfig or a password. Give the **path** of
  the file in `~/.config/lsn/secrets/`, not its content. AWS credentials come from an AWS profile (`AWS_PROFILE`, `~/.aws/`), never from the file.
- A value that depends on a run and belongs to the outputs: those go to the output directory.
