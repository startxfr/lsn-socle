# The environment file

An **environment file** describes one cluster for the playbooks of `startx.lasuite_socle`
([ADR-0002](adr/ADR-0002-ansible-collection-layout.md)). It is a YAML file of Ansible variables, given
to `make run` as `ENV=<file>.yml`. It lives **outside the collection**, in the repository of the person or the
customer, and it **holds no secret**: where a secret is needed it holds the **path** of a file
([ADR-0004](adr/ADR-0004-secrets-and-who-runs-what.md)).

> **Status.** This page covers what the roles and playbooks read today: the role `tofu`, the state bucket,
> the DNS zone, the `aws_ipi` target with the role `openshift_install` (OpenShift and OKD, single node, compact or
> standard), day 2 through Argo CD with the role `gitops`, the read-only role `check`, and the port 25 test through the
> load balancer with the role `lb_test` (WP-0001 T2 to T6, WP-0002). All of that code is written and tested offline;
> **nothing has been run against AWS or a cluster yet**. A key that is not listed here is not read. To run it, follow the
> [first run](user-guide/first-run-aws-ipi.md).
> A commented file to copy: [examples/environment.yml.example](../examples/environment.yml.example).

The `socle_*` keys are the **contract between the environment file and the roles**. A role reads them
only through its own defaults, so the file never names a role. The file holds `socle_*` keys **only**: the options of a role
(`tofu_*`, `openshift_install_*`, ...) are not set from it, see [below](#role-options-advanced) and
[what an environment file never holds](#what-an-environment-file-never-holds).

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
  # parent_zone: example.org         # the parent zone, by name, if it is in this account

socle_cluster_name: lsnsocle-t1      # a DNS label: the cluster is lsnsocle-t1.socle.example.org
socle_openshift:
  version: 4.22.24                   # pinned
  # distribution: ocp               # or okd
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
  # argocd_chart_version: "21.3.513" # the default: cluster-argocd as published (the two passes)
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
| `socle_aws.account_id` | yes, for every AWS root | The AWS account of the environment: 12 digits, quoted, without dashes (the console shows `1234-5678-9012`; write `"123456789012"`). Every AWS playbook checks the format first, in check mode too. The OpenTofu provider **refuses any other account**, so a run with the wrong credentials stops before it creates anything. |
| `socle_aws.region` | yes, for `aws_ipi` | The region of the clusters and of their suite buckets. For the DNS zone it defaults to `socle_state.region`. |
| `socle_state.bucket` | yes, with the `s3` backend | The S3 bucket that holds the OpenTofu state of the environment ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). |
| `socle_state.region` | yes, with the `s3` backend | The region of that bucket. |
| `socle_state.kms_key_arn` | no | The KMS key that encrypts the state bucket. Empty: SSE-S3. |
| `socle_state.output_dir` | no | Where the bootstrap of the state bucket and the DNS zone keep their work directory and local state. Default `~/.local/share/lsn-socle/environments/<environment>/`. **Refused inside a Git repository.** |
| `socle_dns.base_domain` | yes, for `dns_zone` and `aws_ipi` | The public Route 53 zone of the environment, the base domain of its clusters: a cluster is `<cluster>.<base_domain>` and its apps are under `apps.<cluster>.<base_domain>`. The playbook `dns_zone` creates the zone; `aws_ipi` fails at plan time if it does not exist. |
| `socle_dns.parent_zone` | no | The **name** of the parent zone, such as `startx.fr`, **if it is in Route 53 in the same account**. OpenTofu looks it up at plan time (its ID is never written in a file) and creates the NS delegation: **exactly one NS record in the parent zone and nothing else**; it never takes over an existing record, and refuses a `base_domain` that is not inside the parent. The plan says `2 to add` with it, `1 to add` without. Without it, a person adds the name servers (step `output` of `dns_zone`) as NS records in the parent zone. |
| `socle_dns.parent_zone_id` | no | The Route 53 **ID** of the parent zone instead of its name. Rarely needed, and the ID stays out of the repository. |

### The cluster

| Key | Required | Meaning |
|---|---|---|
| `socle_cluster_name` | yes, for a cluster | The name of the cluster, a DNS label: lowercase letters, digits and hyphens, **2 to 19 characters**, starting with a letter, ending with a letter or a digit, without a double dash (the installer cuts a name at 21 characters and collapses dashes in the infrastructure ID of the cloud: a longer name could not be told from another cluster by `scripts/no-other-cluster.sh`). It is in the DNS names of the cluster, in the tag `lsn-socle=<cluster>` of every resource of the run, in the default output directory and in the state key. |
| `socle_target` | for the playbook `tofu` | The OpenTofu root to run, relative to `extensions/tofu`, such as `targets/aws-ipi`. The target playbooks set it themselves. |
| `socle_output_dir` | no | Where the outputs of the cluster go. Default `~/.local/share/lsn-socle/clusters/<cluster>/`. **Refused inside a Git repository**, and it must stay under `~/.local/share/lsn-socle` ([below](#how-a-playbook-runs)). |
| `socle_openshift.version` | yes, for `aws_ipi` | The version, **pinned**: `4.22.24` for OpenShift, `4.22.0-okd-scos.9` for OKD. It selects the `openshift-install` that the role downloads and the release that the cluster gets. |
| `socle_openshift.distribution` | no | `ocp` (default) or `okd`. OpenShift: the installer comes from the Red Hat mirror (only for a version that the execution environment does not already hold), checked against its SHA-256 list, whose inline signature (`sha256sum.txt.gpg`) must be valid for the Red Hat release key shipped in the role (fingerprint pinned) and whose signed text must be the list that was downloaded. OKD: from the `okd-project` release on GitHub, whose checksum list must carry a valid signature by the pinned OKD release key, then the archive is checked against it. OKD needs no Red Hat pull secret (the role writes the placeholder that the OKD documentation gives when no file exists), expects only the community catalog in `check`, and takes the community CloudNativePG by default ([Day 2](#day-2-argo-cd)). |
| `socle_openshift.control_plane_replicas` | no | `1` (default, a single node) or `3`; any other value is refused. With `compute_replicas` it sets the **shape**: 1 control plane node is `sno`; 3 and no worker is `compact` ([WP-0002](wp/WP-0002-okd-sno-and-compact-cluster.md)); 3 and workers is `standard`. |
| `socle_openshift.compute_replicas` | no | Default `0`: the control plane nodes also run the workloads. |
| `socle_openshift.instance_type` | no | The AWS instance type of the control plane nodes. Default by shape, below. |
| `socle_openshift.compute_instance_type` | no | The instance type of the workers. Default by shape, below. |
| `socle_openshift.root_volume` | no | `{size, type, iops}` of the root volume. Default by shape, below. |
| `socle_openshift.imds_authentication` | no | `Required` (default): the nodes need IMDSv2, so a pod cannot read the credentials of its node by IMDSv1 (lsn-security, 2026-12-13). `Optional` is the installer default and lets IMDSv1 through. |
| `socle_openshift.machine_network` | no | The CIDR of the machine network. Default `10.0.0.0/16`. The network type is `OVNKubernetes`. |

**Sizing by shape.** When the file sets none of `instance_type`, `compute_instance_type` and `root_volume`, the role picks them from the shape; a key that the file sets always wins.

| Shape | Control plane nodes | Workers | Root volume |
|---|---|---|---|
| `sno` | `m6i.4xlarge` (16 vCPU, 64 GiB; the whole suite on one node) | none | 250 GiB gp3, 6000 IOPS |
| `compact` | 3 × `m6i.2xlarge`, schedulable | none | 150 GiB gp3, 6000 IOPS |
| `standard` | 3 × `m6i.xlarge` | `m6i.2xlarge` | 150 GiB gp3, 3000 IOPS |

The sizes of `compact` are an estimate until its first run ([ADR-0010](adr/ADR-0010-compact-cluster-and-okd-on-aws.md)): after the day 2, read `oc describe nodes | grep -A8 'Allocated resources'`; if the CPU requests of the cluster pass 85% of what is allocatable, set `instance_type: m6i.4xlarge`. When the file gives `control_plane_replicas`, `check` expects that many nodes in all (`control_plane_replicas` plus `compute_replicas`), counts only the nodes that accept pods for the capacity, and fails when none does.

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

Day 2 on OpenShift goes through the role `gitops` (on OKD, `render` works and `apply` is refused until the OKD variants of the charts exist: [ADR-0010](adr/ADR-0010-compact-cluster-and-okd-on-aws.md))
([ADR-0007](adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)): `lsn-socle` installs Argo CD and one root
`Application`, and Argo CD installs the operators and `lsn-operator` from the charts of the STARTX helm-repository.
The block `socle_gitops` is optional for the other playbooks. The defaults follow the charts published on 2026-12-28: `cluster-argocd` 21.3.513 for
the two passes and `suite` 21.3.509 for the root (the La Suite root moved from `cluster-argocd` to chart `suite` that day).

| Key | Required | Meaning |
|---|---|---|
| `socle_gitops.argocd_chart_version` | no | The version of the chart `cluster-argocd` of the two passes, which ships `values-gitops.yaml`. Pinned, never a moving branch. Default `21.3.513`. From that version its `values-aoa-lasuite.yaml` is a tombstone (the root is in chart `suite`), and the role admin of the AppProjects of its own values files goes to `system:cluster-admins` only: the role renders none of those AppProjects (`values-gitops.yaml` sets `argocd_project.enabled: false` for both passes). |
| `socle_gitops.chart_repo_url` | no | The release index of the helm-repository. Default `https://sx-helm-repository-prod.s3.eu-west-3.amazonaws.com/21`, the repository of the line 21, which never loses a version: `stable` keeps only the two latest versions of each chart (since 2026-12-17), so a pin there stops working when `stable` rotates. |
| `socle_gitops.operator_channel`, `operator_version` | no | The OpenShift GitOps operator, pinned. Defaults `gitops-1.22` and `v1.22.6` (starting CSV `openshift-gitops-operator.v1.22.6`, approval Automatic). It runs in the namespace `openshift-gitops-operator`, which the role creates. |
| `socle_gitops.operator_infra_nodes` | no | Default `false`. `true` only on a cluster with infra nodes: on a single node or a compact cluster the operator would stay `Pending`. |
| `socle_gitops.argocd_values` | no | More values for `cluster-argocd`, merged last into both passes. They can still change the health checks of pass 2 (for example through `argocd.spec`, which the chart puts into the `ArgoCD` resource): the role adds the checks of the `Suite` and the `SuitePlatform` from the verified `suite` archive, but does not stop these values from overriding them (v0.12 list). |
| `socle_gitops.root_chart` | no | The chart of the root `Application`: `suite`, the only value accepted (the root of `cluster-argocd` is refused, by the role and by `verify_charts.py`). |
| `socle_gitops.root_chart_version` | no | The version of chart `suite`. Default `21.3.509`. The versions of the operator and of the Suite that its root installs are read from the chart before a run. Its AppProject `lasuite` has one role, for the group `system:cluster-admins` only (the role refuses any other role), and exact destinations: six fixed namespaces and the platform and Suite namespaces. The root itself comes from the release index `/21`. Its 15 children read the `stable` index, five of them at the version of chart `suite`: a root on `suite` X needs X, and the child versions that X renders, kept in `stable`, whatever index the parent reads. Otherwise it fails closed: a new `apply` is refused at the pull of a child, and live children get a `ComparisonError`, with no prune. The owner keeps them: a pin in `argocd_pins` of the helm-repository (the file of helm-hachley, through lsn-main), or the default of this role moves before `stable` rotates. |
| `socle_gitops.root_value_files` | no | Default `[values-aoa-lasuite.yaml]`. |
| `socle_gitops.argocd_values_file` | no | The values file of both passes, shipped in the pinned chart. Default `values-gitops.yaml` (`values-lasuite-gitops.yaml` before 21.3.513). It no longer holds the health checks of the `Suite` and the `SuitePlatform`: pass 2 adds them from `examples/argocd-health.yaml` of the verified `suite` archive, and stops if the pass-2 values do not hold them once each. `socle_gitops.argocd_values` can still override them (its row). |
| `socle_gitops.platform_namespace`, `suite_namespace` | no | The namespaces of the `SuitePlatform` stack and of the `Suite`. Defaults `lasuite-dev` and `lasuite-dev-allinone`. They must differ, start with `lasuite-` (the pattern of the AppProject of the suite; a name such as `team-x` fails the render of the chart), and neither may be the Argo CD namespace. |
| `socle_gitops.namespace_admins` | no | A **list** of the users who may have made a namespace that Argo CD manages (the annotation `openshift.io/requester`). Default `kube:admin` and `system:admin`. A namespace that exists must carry the marker of this role whatever its requester (an existing namespace without the marker is refused). `apply` creates every namespace that Argo CD will manage itself, as the administrator and marked with the annotation `lsn-socle.startx.fr/created-by` (platform, Suite, `lasuite-operator`, the namespaces of the cluster-wide operators of the root, those of `socle_gitops.secrets`), and **refuses**, before it writes anything, right after the creation and right before the root Application, a namespace that another user made and a role binding for a user, a group or a service account that is not an administrator or the platform. After the first sync the chart writes the requester `project`, which proves nothing: it is accepted only with the marker. If the requester is an administrator, add them here; delete a refused namespace only if it holds no data. |
| `socle_gitops.namespaces_adopted` | removed | Refused if set (user decision of 2026-12-14: no adoption). `apply` takes only a namespace that it created itself, with the marker. A namespace that an earlier release set up is handled by hand: see [Namespaces of an earlier release](#namespaces-of-an-earlier-release). |
| `socle_gitops.root_prune` | no | Default `true`. Set `false` for the first `apply` on a cluster whose root Application was written by an earlier release (it may hold more than `root.vars`: `apply` then refuses to replace it while the root prunes). Replacing the root changes what the chart renders, and a pruned child with its finalizer cascades to the Suite; the children keep their own prune, so read their `syncPolicy` too. The root is replaced with `force`, which drops a finalizer of an older root. The AppProject is replaced the same way, and both are read back and compared with what was rendered. |
| `socle_gitops.s3_secret_name` | no | The name of the S3 Secret of the suite. Default `lasuite-s3`. |
| `socle_gitops.domain` | no | The apps domain. Default `apps.<cluster>.<base domain>`. |
| `socle_gitops.cnpg_source` | no | The catalog of CloudNativePG: `certified-operators` (default) or `community-operators` (default on OKD); any other value is refused. |
| `socle_gitops.s3_region`, `s3_endpoint`, `bucket_prefix` | no | The object storage of the suite. Defaults: the region of `socle_aws`, `https://s3.<region>.amazonaws.com` (derived from the buckets that `socle_suite_s3` provisions), and the prefix of the first set of `socle_suite_s3`. **The three are required** by chart `suite`: when no bucket is provisioned here (a store on premises), set `s3_endpoint` and `bucket_prefix` (and `s3_region` when `socle_aws` has no region); when buckets are provisioned and `s3_endpoint` differs from the derived endpoint, the run stops (one source of truth). `s3_endpoint` must be `https://` followed by a DNS name of at least three labels (no `http`, no IP address, no credentials, no path, query or fragment, no `localhost`, `*.local`, `*.internal`, `*.svc`, `*.cluster` or `*.pod` name): the role refuses anything else before the chart sees it. |
| `socle_gitops.root_values` | removed | Refused if set. The chart declares exactly the vars that the role sets from the keys above, and refuses any other (helm E1 v7), so a free-form value could only bypass the checks or break the root. The root Application carries `root.vars` and nothing else, so no key can reach the AppProject of the Suite. The ten variables of `root.vars` are all required, none may be empty (the role names the empty ones), and every value is `A-Za-z0-9._:/-` only. |
| `socle_gitops.secrets` | no | The Secrets that Argo CD must never carry: a list of `{name, namespace, env_file}`. `env_file` is the **path** of a file of `KEY=VALUE` lines (blank lines and `#` comments are skipped, a value may contain `=`); its content is read on the controller and never logged. For example `lasuite-s3`, from `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. |
| `socle_gitops.suiteplatform.name` | yes, for `gitops` | The `SuitePlatform` of the root (`root.vars.platformName`), waited for at the end. It is **cluster-scoped, so it has no namespace**. Empty: refused (chart `suite` requires it). |
| `socle_kubeconfig` | no | The **path** of the admin kubeconfig. Default `<output dir>/installer/auth/kubeconfig`, which `aws_ipi` `install` wrote. For a cluster that `aws_ipi` did not install, do not set it by hand: give `KUBECONFIG_FILE=<path>` to `make run` ([below](#how-a-playbook-runs)). Read by `gitops`, `check` and the port 25 test. |
| `socle_test_source_cidr` | for `port25-apply` | The client that may connect to the port 25 test, such as `<your public IP>/32` (an IPv4 `/24` to `/32`; empty, the world and a wider range are refused). **Command line only**, with `EXTRA="-e socle_test_source_cidr=..."`: it is your address, so it stays out of every file. |

What the step `gitops` does, in two passes (helm checks the `ArgoCD` kind before the operator has created it, so the
operator comes first):

1. **Pass 1:** the chart `cluster-argocd` installs the GitOps operator and waits for it. A GitOps `Subscription` that this
   run did not make is **adopted**: no second one is created.
2. **Pass 2:** the `ArgoCD` instance, which takes over the default `openshift-gitops`, with tracking by annotation.
3. The Secrets from `socle_gitops.secrets`, then the `AppProject` `lasuite` and the root `Application` `lsn-socle-root`.
4. It waits until every `Application` is `Healthy` and `Synced`, then the `SuitePlatform` is `Available`, then every `Suite` of the Suite namespace is
   `Available` and `AppsReady`, none `Degraded` (read by the role itself, with the rules of the health checks of chart `suite`).

### Moving a root to chart suite

`apply` never moves a root `Application` that runs chart `cluster-argocd` (the La Suite root before 2026-12-28): it stops with "runs another chart than
suite, or has spec.sources or no spec.source". No cluster that this repository installed holds one today. For a cluster that does, the owner moves its
parent by hand, with the cluster owner's go, following the section "La Suite root" of the README of chart `suite` (helm-repository). Every write has a
read or a dry run before it.

Hygiene first: the live values of the parent (`root.vars`, such as `s3Region` and `bucketPrefix`) and of its children appear in `-o yaml`, in
`argocd app get` and in `argocd app diff`. Read them in a private terminal, and filter the other reads with `jsonpath` or `jq` as below. The patch file is
mode `0600`, outside any Git tree, and deleted at the end.

1. Read the parent: its chart, `targetRevision`, `repoURL` and `valueFiles`, and the names of its ten variables; write down every live value (none has a
   default any more). Check that `spec.sources` is absent
   (`kubectl -n <Argo CD namespace> get application <parent> -o jsonpath='{.spec.sources}'` prints nothing). List the Applications of the project
   `lasuite` with their destination namespaces:
   `kubectl -n <Argo CD namespace> get applications -o jsonpath='{range .items[?(@.spec.project=="lasuite")]}{.metadata.name} {.spec.destination.namespace}{"\n"}{end}'`.
   A namespace outside the eight of the new AppProject (`rhcertmanager-operator`, `default-cloudnativedb`, `opensearch-operator`,
   `openshift-cluster-node-tuning-operator`, `openshift-marketplace`, `lasuite-operator`, and the platform and Suite namespaces): stop, that
   Application would get "destination not permitted". If the parent is itself managed (an app of apps, an ApplicationSet, a Git source), do every step
   in that managing source with its automated sync and selfHeal off, and never create a second parent.
2. Check that no operation is in flight: `kubectl -n <Argo CD namespace> get application <parent> -o jsonpath='{.status.operationState.phase} {.operation}'`
   shows neither `Running` nor an operation. Otherwise run `argocd app terminate-op <parent>` first and read again: a running automatic sync goes on
   after the next command. Then `argocd app set <parent> --sync-policy none`, and `argocd app get <parent>`: automated is gone. Read
   `spec.syncPolicy` now, for step 3.
3. Write a JSON patch to a file, not a merge patch: a merge patch keeps every key that it does not name, so the old `valuesObject.application` (or
   `values`, `parameters`) would stay next to `root.vars`. The file holds, in this order:
   - `test` operations on `/metadata/resourceVersion`, on `/spec/syncPolicy` (the value read at step 2: automated is still off at the write), and on
     `/spec/source/chart` and `/spec/source/targetRevision` (the values read at step 1): the write fails if the parent changed since (a managing
     source, another edit). Argo CD writes the status of the parent often, and each write moves `metadata.resourceVersion`: read it
     (`kubectl -n <Argo CD namespace> get application <parent> -o jsonpath='{.metadata.resourceVersion}'`) right before the dry run and the write
     below, not at step 2. A failed `test` means read again: go back to step 2 (no operation in flight, automated still off), then read the
     resourceVersion again and write the file again. A `test` that fails again on a fresh resourceVersion means the parent changed (its chart, its
     revision or its sync policy): stop, and start again from step 1. Never drop the `test` to make the write pass;
   - one `replace` of the whole `/spec/source`, set to exactly `{"repoURL": <as read at step 1>, "chart": "suite", "targetRevision": "21.3.509",
     "helm": {"valueFiles": ["values-aoa-lasuite.yaml"], "valuesObject": {"root": {"vars": {...}}}}}` with the ten variables. Nothing of the old
     source stays.

   Run it with `kubectl -n <Argo CD namespace> patch application <parent> --type json --patch-file <file> --dry-run=server -o json`, piped to
   `jq '.spec.source | {chart, targetRevision, keys: keys, helm: (.helm | keys), values: (.helm.valuesObject | keys), root: (.helm.valuesObject.root | keys)}'`
   (keys only): the chart is `suite`, the revision the pinned one, `helm` holds `valueFiles` and `valuesObject`, which holds `root`, which holds
   `vars`, and nothing else. Anything else: stop. Then run the same patch without `--dry-run`.
4. `argocd app diff --refresh <parent>` (or check first that `status.sync.comparedTo.source` is the new source: a diff against the old one proves
   nothing). Only the differences that the README lists may appear (the parent's chart; the five children that ran `cluster-lasuite` now run `suite`;
   `helm.values` becomes `helm.valuesObject`; `root.enabled: false` and the revision of the five; the version of the RHBK operator; from 21.3.501 also
   the exact destinations of the AppProject). Anything else: stop, do not sync.
5. `argocd app sync <parent>`, then wait for the 15 children `Healthy` and `Synced`. A RHBK `Subscription` that exists already follows its channel:
   its `startingCSV` acts only at the first install, so the sync does not move a running operator. Run the step `check` (day2) and require
   "Keycloak operator and pods" PASS: it is the only measure of the CSV and of the images that run.
6. Before turning automated sync back on with prune, check that `argocd app get <parent>` shows no resource that requires pruning; if one does, stop and
   review it. Then turn automated sync back on, with the prune and selfHeal of step 1, and read it back with `argocd app get <parent>`.

Never delete and recreate the parent: `argocd app delete` cascades (with the resources finalizer, it deletes what its children deploy), and
`kubectl delete` orphans the children, which then run with no parent. Whatever index the parent reads, its 15 children read `stable`: the `suite`
version and the child versions it renders must stay there (`argocd_pins` of the helm-repository, or a newer default), or the children fail closed.

The root `Application` prunes. For that to be safe, Argo CD tracks by annotation (the app charts already use the
label `app.kubernetes.io/instance`), and no `Application` takes the name of an app (`docs`, `drive`, `messages`,
`filescanner`) or `<suite>-valkey-*`: the role refuses such a name. Only the names and defaults above are options: the
operator namespace and the Argo CD instance (`openshift-gitops`) are fixed.

### Namespaces of an earlier release

`apply` does not adopt a namespace (user decision of 2026-12-14, confirmed on 2026-12-15 for the reading by hand too). Whoever made a namespace is
administrator in it, and Argo CD then manages it with their rights inside, so `apply` takes only a namespace that it created itself, in this run or in
an earlier run of this release: it creates what did not exist, with no marker, checks that the answer is a creation and takes the uid, then marks it
with the annotation `lsn-socle.startx.fr/created-by: lsn-socle` by a patch that tests that uid. An earlier release let the chart create them: they
carry the requester `project` and no marker, so `apply` refuses them before it writes anything, and `socle_gitops.namespaces_adopted` does not exist.

There is no way to keep such a namespace by reading it and annotating it. What a reading shows (role bindings, workloads, service accounts, the names
of the token Secrets) is not all of it: a token that was requested through the API (`TokenRequest`) leaves no Secret, so the reading cannot tell who still
holds access. The way out is a migration, one namespace at a time:

- **An operator namespace** (`lasuite-operator`, `opensearch-operator`, `rhcertmanager-operator`, `default-cloudnativedb`, `cert-manager`) holds no data
  of the suite: delete it, wait until it is gone, and run `apply`, which creates it again. Deleting it removes its service accounts, so a token that
  was bound to one of them stops working.
- **A data namespace** (the platform one and the Suite one) holds the databases and the files. Back them up first (the CloudNativePG backups and the
  S3 buckets of the suite), delete the namespace, wait until it is gone, run `apply`, restore, and check the restore before anyone uses the suite.
  This loses what was not backed up.

This is a **Breaking** change of the release, designed offline and **not tested on a cluster**.

What the checks cover, and what they do not:

- They read the `RoleBinding` objects of the namespaces that Argo CD manages and judge the subjects by exact names. They do **not** read
  `ClusterRoleBinding` objects or aggregated `ClusterRole` objects that are bound to the accepted service accounts, and they do not judge the `roleRef`.
- The guarantee is a point in time: a target that is deleted after the run can be requested by someone else before Argo CD creates it again, and
  nothing in this role notices. Run `check-cluster` again after any deletion.
- The charts are rendered offline, without the capabilities of the cluster (no `--kube-version`, no `--api-versions`): a chart that branches on
  `.Capabilities` could render other destinations in Argo CD than the ones that were checked. The check of the destinations is made on that rendering.
- The `cluster-admins` group is accepted by name, as one of the admin groups. It does not exist in OpenShift 4 by default, and with a group
  synchronisation from an identity provider its members may be users that you did not intend. Create it yourself, or list the groups you accept.
- That a project administrator cannot edit the marker annotation (nor set or remove `openshift.io/requester`) is **verified on OpenShift 4.22.24, on the
  STARTX SNO, on 2026-12-15** (the check `s9-check` of lsn-main, as a project administrator, with server dry runs): on the Namespace the patch is
  Forbidden; through the Project API the change is refused as immutable ("field is immutable, try updating the namespace"). A `ProjectRequest` that
  carries the marker has it dropped (only the description, the display name and the requester are kept), so a project made in between never carries it.
  **Not verified:** OKD and other OpenShift versions; a cluster where the project template or an admission policy is changed.

## How a playbook runs

Every playbook runs through **ansible-navigator, in the execution environment** (EE) of the collection, with one
command ([ADR-0006](adr/ADR-0006-execution-environment-and-ansible-navigator.md)):

```sh
make run PLAYBOOK=<state_bucket|dns_zone|aws_ipi|gitops|check|tofu> ENV=<environment file> STEP=<step> [SHA=<plan sha256>] [KUBECONFIG_FILE=<path>] [EXTRA='-e key=value']
```

`ENV` is the environment file, `STEP` is `socle_step`, `SHA` is `tofu_apply_sha256`, `KUBECONFIG_FILE` is the kubeconfig of a
cluster that `aws_ipi` did not install, and `EXTRA` adds options.
What `make run` does for you:

- It mounts, **at the same absolute paths** as on the host, so that every printed path stays valid: the environment
  file (read-only), `~/.config/lsn/secrets/` (read-only, when it exists), and `~/.local/share/lsn-socle/`
  (outputs) and `~/.cache/lsn-socle/` (installer cache), read-write.
- **AWS credentials come from a profile of the lab.** `~/.config/lsn/aws/` (`config`, and `credentials` for static keys;
  the lab profile only, [how to create it](user-guide/first-run-aws-ipi.md)) is mounted read-only at its host path, with
  `AWS_CONFIG_FILE` and `AWS_SHARED_CREDENTIALS_FILE` set to its files, and `~/.aws/sso/cache/` read-only at
  `/root/.aws/sso/cache` (the home inside the container, where the SSO token cache is looked up). The rest of `~/.aws/` is not
  mounted. Select the profile with `AWS_PROFILE` (and `AWS_REGION`) on the host.
  **Credentials given only as environment variables are not passed into the container.** For an SSO profile, run
  `AWS_CONFIG_FILE=~/.config/lsn/aws/config aws sso login --profile <profile>` on the host first: a read-only mount cannot refresh a token, and `make run` checks
  the profile on the host before it starts (it skips that check with `EXTRA='--check'`).
- With `KUBECONFIG_FILE`, it mounts that kubeconfig **read-only** at its host path and passes it as `socle_kubeconfig`.
- It passes the host home as `LSN_SOCLE_HOME`: a **leading `~` in a path of the file means the host home**, so
  `~/.config/lsn/secrets/pull-secret.json` is the file on your machine.
- It **refuses an output directory inside a Git repository**, and the roles refuse one outside
  `~/.local/share/lsn-socle`, whose files would be lost with the container.

The image is the one that `ansible-navigator.yml` pins by digest, `quay.io/startx_lsn/lsn-socle-ee` (`make ee-pull`;
`make run` pulls it when it is missing). `make ee-build` builds `localhost/lsn-socle-ee:dev` from your tree, which the tests
use and which `make run EE_IMAGE=localhost/lsn-socle-ee:dev` tries (a change of a role needs a rebuild); `make ee-check` prints its tool versions and ends with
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
| `aws_ipi` | `plan`, `apply`, `output`, `install-config`, `install`, `gitops-render`, `gitops`, `check-cluster`, `check`, `port25-render`, `port25-apply`, `port25-read`, `port25-delete`, `destroy-cluster`, `destroy-plan`, `destroy-apply` | `socle_cluster_name`, `socle_environment`, `socle_aws.account_id` and `region`, `socle_dns.base_domain`, `socle_openshift.version`, `socle_state.*` |
| `gitops` | `render`, `apply` | `socle_cluster_name`, `socle_environment`, `socle_gitops.*`. For a cluster that `aws_ipi` did not install, `KUBECONFIG_FILE` |
| `check` | `cluster`, `day2` | `socle_cluster_name`, `socle_openshift.version` (its minor). For a cluster that `aws_ipi` did not install, `KUBECONFIG_FILE` |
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
| `check-cluster`, `check` | the cluster, read-only | The role `check` ([below](#the-checks)). `check-cluster`: the cluster only. `check`: also the prerequisites, Argo CD and the `SuitePlatform`. |
| `port25-render` | no | Writes the manifests of the port 25 test in `<output dir>/lb-test/`. |
| `port25-apply`, `port25-read`, `port25-delete` | the cluster | A throwaway test of **inbound TCP on port 25** through the AWS network load balancer (MetalLB cannot work in a VPC): a namespace `lsn-nlb-test`, a server that answers with the client address it sees, and a `LoadBalancer` Service open to `socle_test_source_cidr` only. `read` prints the load balancer hostname and the `nc` commands; `delete` removes the Service first, then the namespace. |
| `destroy-cluster` | yes | `openshift-install destroy cluster`. Runs only with `EXTRA='-e openshift_install_confirm_destroy=<cluster>'`, typed by the person. |
| `destroy-plan`, `destroy-apply` | yes | Remove the OpenTofu resources of the run, after the cluster is gone: the plan, then `SHA=<sha256>` to apply it. |

**Order of a first run:** the state bucket (once per environment) → `dns_zone` (once per environment; then the
NS delegation, made by OpenTofu with `parent_zone`, else a person adds the NS records in the parent zone) → `aws_ipi`: `plan`, `apply`, `install-config`, `install`, `check-cluster`, then `gitops-render`, `gitops` and `check`. The teardown
runs in the reverse order. The whole run, command by command, is in the [first run](user-guide/first-run-aws-ipi.md). The state bucket and the DNS zone outlive the runs; they carry the tag
`lsn-socle-environment=<environment>`, and everything else the tag `lsn-socle=<cluster>`.

The procedure of the state bucket is in
[extensions/tofu/targets/state-bucket/README.md](../extensions/tofu/targets/state-bucket/README.md).
**Status of all of it: code done, not run yet.**

### The checks

The role `check` reads the cluster and never a Secret. Each check is `PASS`, `WARN` or `FAIL`; the report is printed and
written to `<output dir>/check-report.txt` (mode 600; **a later run overwrites it**), and the step fails if a check is
`FAIL`.

| Scope | Checks |
|---|---|
| `cluster` (8) | the OpenShift minor, the cluster version Available and not Failing, the cluster operators, the nodes Ready, the allocatable capacity (15 vCPU and 55 GiB, `WARN` only), one default StorageClass, the router domain, the catalogs `READY` |
| `day2` | the above, plus user workload monitoring (`WARN`), the SCC `lsn-opensearch`, the CRDs that the suite needs and the version each serves, the Argo CD Applications of La Suite `Healthy` and `Synced`, the `SuitePlatform` `Available`, and no Application of any namespace that carries a secret-like name in its Helm parameters, values, `valuesObject`, plugin env or jsonnet variables (`FAIL`, names only, never a value; the name of a Secret is accepted, a password is not) |

## What the roles do with the keys

| What | Value |
|---|---|
| Work directory | `<output dir>/tofu/`: a copy of `extensions/tofu`, where `tofu` runs. The installed collection is never written. |
| Variables of the root | written to `<work dir>/<target>/lsn-socle.auto.tfvars.json` (mode 600): `cluster_name`, `environment`, `tags`, plus the variables that the playbook gives. Every root declares these three and uses `tags` as the default tags of its provider. |
| Backend | the role writes the backend block itself, `lsn-socle-backend.tf` in the work directory, from `socle_state` ([ADR-0003](adr/ADR-0003-opentofu-state-on-s3.md)). Roots declare none. |
| State | key `<cluster>/<target name>.tfstate` in the bucket (the DNS zone: `environment/dns-zone.tfstate`), native lock file, encrypted |
| Plan | `lsn-socle.tfplan`, its text `lsn-socle.tfplan.txt` and its SHA-256, in `<work dir>/<target>/` |
| Installer | `<output dir>/installer/`: `install-config.yaml`, `metadata.json`, `auth/`, the installer log and state file. Next to it, in `<output dir>/`: `install-config.yaml.kept`, a copy with the pull secret redacted. After an install and a destroy the role makes the whole installer directory readable by your user only |
| Run tag | `lsn-socle=<cluster>` on every resource, also on those of the installer (`userTags`); the state bucket and the DNS zone carry `lsn-socle-environment=<environment>` instead, since they outlive the runs |

In check mode (`--check`, through `EXTRA='--check'`) the roles validate their inputs and run nothing.

## Role options (advanced)

The roles have options of their own, in their argument specs:
[roles/tofu/meta/argument_specs.yml](../roles/tofu/meta/argument_specs.yml),
[roles/openshift_install/meta/argument_specs.yml](../roles/openshift_install/meta/argument_specs.yml) and
[roles/gitops/meta/argument_specs.yml](../roles/gitops/meta/argument_specs.yml). **None is set from the environment file.** The playbooks set the ones
that wire a step (`tofu_action`, `tofu_state_key`, `tofu_backend`, `tofu_variables`, `tofu_tags`, ... come from the playbook and the `socle_*` keys), and a
person gives the three confirmations of one run, and nothing else, on the command line with `EXTRA`:

| In `EXTRA` | Meaning |
|---|---|
| `-e tofu_unlock_id=<id> -e tofu_unlock_confirm=<id>` | remove a stale lock of the state, typed twice by the person |
| `-e openshift_install_confirm_destroy=<cluster>` | confirm `destroy-cluster` |
| `-e socle_<key>=<value>` | a `socle_*` value for this run only, for example `socle_test_source_cidr` of the port 25 test |
| `--check`, `--diff` | check mode, diff |

The plan to apply is `SHA=<sha256 printed by the plan>` of `make run`, never a key of a file. The value of a pair is made of `A-Za-z0-9._/:@,~-` and is not empty.

## What an environment file never holds

- A key that is not `socle_*`. `make run` refuses the file otherwise. The names that a role sets itself (`openshift_install_on_path`,
  `openshift_install_sha256`, `gitops_ns_squatted`, ...) would skip a verification or make a check pass if they came from outside, because extra variables
  beat every fact; the role `guard` runs first in every playbook and refuses them too, whoever passes them. The per-run confirmations (`tofu_apply_sha256`,
  `tofu_unlock_id`, `openshift_install_confirm_destroy`, ...) are typed on the command line, not kept in a file.
- A Jinja template (`{{`, `{%`, `{#`), a `#jinja2` header, a YAML tag (`!!omap`, `!!binary`, `!vault`...), an anchor or an alias, a control character, a number
  beyond 2^53, a NaN, or more than one YAML document. Ansible renders extra variables lazily, so a template can give one answer at a check and another at the
  write that follows, or run a command on the controller (`lookup('pipe', ...)`). Write the value itself. A file that is refused for one of these gives exit
  code 1, also a file with several YAML documents (a file that cannot be read as YAML gives 2); the message names the line, never the value or the name of a key. Also refused: a
  key that starts with `__ansible`, a format, private-use or unassigned character (a right-to-left mark, a zero-width space, a byte-order mark inside a string), and
  `socle_step`, `socle_kubeconfig` as keys (the checker sets them from `STEP` and `KUBECONFIG_FILE`; `EXTRA` cannot give them either, nor `tofu_apply_sha256`).
- **How the file reaches Ansible.** `make run` does not give your file to Ansible. `scripts/normalise-run.py` parses it with a YAML loader that accepts no tag, judges it,
  and writes the **one** file of extra variables that Ansible gets (strict JSON, mode 0600, in a fresh directory of the run under `~/.local/state/lsn-socle`, which no run mounts, removed on exit; only that file is
  mounted, read-only), with
  `socle_step`, `tofu_apply_sha256` (from `SHA=`), `socle_kubeconfig` (from `KUBECONFIG_FILE=`) and the pairs of `EXTRA`. `scripts/make-run.sh` builds the command
  from validated words; `STEP` is `[a-z0-9-]` up to 40 characters, `SHA` is 64 hexadecimal digits, a path has no `..`, `EXTRA` has no quote, backslash, `$` or
  other shell character. **The only supported and checked path is `make run`.** A direct `ansible-playbook -e @file` gets the guard of the playbook and nothing
  else: templates and keys of its extra variables are NOT checked.
- **The navigator gets an empty environment.** `ansible-navigator` forwards every `ANSIBLE_*` and `ANSIBLE_NAVIGATOR_*` variable of your shell into the container (a
  `ANSIBLE_COLLECTIONS_PATH` would replace the collection, and with it the guard) and writes the variables it is given as lines of the environment file of podman, so
  `scripts/make-run.sh` runs it with `env -i` and a short list, each value on one line and checked: `LANG`, `LC_ALL`, `LC_CTYPE`, `TERM`, `AWS_PROFILE`, `AWS_REGION` and
  `AWS_DEFAULT_REGION` (validated in every mode, in the C locale so that no letter outside ASCII passes, or left out when empty), `PATH` (at most 4000
  printable ASCII characters, absolute directories only; the navigator, podman, the AWS CLI and `PYTHON` are found there, while the scripts run their own
  tools, the checker and `refuse-git-path.sh` with `PATH=/usr/bin:/bin` only), and, **derived from your home directory, never taken
  from your shell**: `XDG_CONFIG_HOME`, `XDG_DATA_HOME` (podman finds its images there), `PYTHONUSERBASE`, `XDG_RUNTIME_DIR` (`/run/user/<uid>`, when it exists) and
  `DBUS_SESSION_BUS_ADDRESS` (its `bus`, when it exists); plus `ANSIBLE_NAVIGATOR_CONFIG` set to the `ansible-navigator.yml` of the tree, by its absolute path. Its
  `HOME` is an empty directory of the run, so the runner mounts no `~/.ssh` into the container and the navigator reads no settings file of your home. `SSH_AUTH_SOCK` is
  not passed. **It runs from an empty directory of the run:** ansible_runner mounts the current directory read-write into the container (and the directory of a
  playbook given by a host path), so run from the tree it gave the container `release.mk`, `ee/pin.sh`, the `Makefile`, `.git` and the `.terraform` of the host
  to rewrite (lsn-security, round 10, sixth pass). The playbook is a name of the collection, and every file given is an absolute path. The targets `test-*` and
  `ee-check` run the navigator the same way through `scripts/navigator.sh` (an empty directory, `env -i`, a private empty `HOME`, the log in
  `~/.local/state/lsn-socle`; the home, the variables of the terminal and `PATH` judged by the same rules as `make run`, from `scripts/run-rules.sh`; the
  tree and the home with plain characters; a `HOME` inside the tree refused); the tests get the tree **read-only** at `/lsn-socle-tree`, and `ee-check` a fake AWS directory that the script makes. Their
  image is free (`EE_LOCAL`, `EE_IMAGE`): `ee-check` mounts nothing of yours, but the tests mount the tree read-only, so anything secret left in it
  (untracked or ignored files, credentials in `.git/config`) is readable by that image, which has network access: keep no secret in the tree; `make test-make` checks the argument vector given to podman for `make run`,
  `test-*` and `ee-aws-profile` (no other mount, no `.ssh`, no agent, a fixed list of variables). **Residual:** the host-side runner writes its status files into a directory the container can write. **Residual:** a runner automount of the host's whole `/etc/ssh/` directory, read-write, when the host has SSH known hosts; under rootless podman the container reads there only what you can read (the SSH client settings, the public host keys, the known hosts) and writes nothing. `make run` and the test targets refuse root (your uid mapped through `/proc/self/uid_map`) and run only when podman itself says that it runs rootless. **Residual:** the map is read one level up only: a uid that maps to an unprivileged uid of a namespace that root made several levels up passes; and a toolbox or a distrobox with keep-id (your uid maps to root of the namespace above) is refused, with a message that says so: run it on the host. **Residual:** the output of the containers is filtered for a UTF-8 terminal (every control character but the tab and the line break, the C1 ones of UTF-8 too, and a byte c2 that ends a line, is printed as `?`); a terminal in an 8-bit Latin locale could still read a lone byte 0x9b as a control, and the filter holds a whole line in memory, so a line without end grows the memory of `make run` (6 MiB for a line of 2 MiB). **Residual:** the log of the navigator (`~/.local/state/lsn-socle/ansible-navigator.log`) holds what the containers printed, unfiltered: read it with `cat -v` or `less`, not `cat`. **Residual:** podman
  still reads your own `~/.config/containers/containers.conf` (volumes, environment, another engine): it is yours, as are the files that podman and the navigator find in
  your home. **Residual:** `make run`, the test targets and `ee/pin.sh` trust the environment of your shell: exported shell functions (`BASH_FUNC_*`),
  `SHELLOPTS`, `BASHOPTS` and `PS4` change or run code in `/bin/sh` when it is bash, before any check; and `make` itself is found on your `PATH`, so never put a
  directory of lsn-socle in it (the Makefile refuses such a `PATH` before it runs any program, through `scripts/path-check.sh`, run by `/bin/sh`: every
  entry, split on `:` only, by its written path, every link on its way and its real path, no entry under `/proc`, no `~` or `%`; then the recipes run
  with `/bin/sh`, called by its absolute path too, and find their tools, `awk`, `git`, `date`, `curl`, podman, the navigator, on that judged `PATH`; only
  `sed` at parse time is called by its absolute path). `PATH` and `SHELL` cannot be typed on the command line of `make` (nor through `MAKEFLAGS`): make
  runs its own `$(shell ...)` calls, the `PATH` check among them, with the `PATH` it started with. A variable whose name holds another character than
  `A-Za-z0-9_` is left as it came when it comes from the environment (make passes it to the recipes untouched, and the Makefile reads no such name: the
  functions that bash exports are such names), and refused when it is typed. **Residual of make itself:** a `$(...)` in the NAME of a variable typed on
  the command line (`make 'a$(shell ...)=1'`) is expanded by make while it reads its arguments, before the first line of any Makefile, when `SHELL` is set,
  which is the normal case: no Makefile can stop it, and it is your own command. **A link inside a directory of lsn-socle is the container's:** an entry of
  `PATH`, a program and every directory on its way (a `python` of a virtual environment reads `pyvenv.cfg`, `lib/`, `lib64/` and the `home` that
  `pyvenv.cfg` names, from the directory it was started from, so those are judged too), the interpreter of its `#!` line (followed when it is itself a
  script, four levels at most; `env` only with the plain name of a program, found on that judged `PATH`), `ENV`, `KUBECONFIG_FILE` and `TOOLS_BIN` are
  refused when any hop of their path is in such a directory, not only their end, since the container can point that link elsewhere after the check. The
  written path counts as a whole too (a `~/.cache` that is a link still holds `.cache/lsn-socle`), anything under `/proc` is refused however it is
  written, and a directory on the way that cannot be searched, or a path of 4096 bytes or more, is a refusal, not a missing part.
  `scripts/no-other-cluster.sh` applies the same rules to the entries of its `PATH`, to `aws` and to `python3`. The checker runs under `env -i` too, with `HOME`, `PATH` (`/usr/bin:/bin`) and the `RUN_*` it reads, and `python -E` (and `-P` where Python has it), and never with the user
  site of `HOME`: `-s` where PyYAML is still found with it, otherwise an empty user base of the run (the Python of Fedora and RHEL also drops
  `/usr/local/lib/python3.X/site-packages` under `-s`); so **PyYAML must come from the system** (`dnf install python3-pyyaml`, `apt install python3-yaml`) or from the interpreter you give in
  `PYTHON` (a virtual environment); a PyYAML installed with `pip install --user` is not seen, and the run stops with "PyYAML is missing". `HOME` must be a
  directory of yours that neither the group nor everyone can write, written plainly (no `//`, `.` or `..` segment, no `/` at the end). The probe that looks
  for PyYAML runs with `-I`. The navigator starts only with the file of extra variables that the checker wrote. This covers the checker: the navigator itself is
  Python from your home (`PYTHONUSERBASE=$HOME/.local`, where `pip install --user` puts it), and reads your own user site.
  The run refuses to start when there is an `ansible.cfg` in the directory (Ansible would read it).
- **What is mounted.** `KUBECONFIG_FILE` must be an existing file whose **real path** (links resolved) is made of `[A-Za-z0-9._/~-]` only, in a directory that only you
  can write (owner, no group or world write): a link to a file in a directory that someone else named is refused. **The other directories of the run have one place each** (user
  decision of 2026-12-20, fixed paths; lsn-security round 10: a list of what to refuse always missed a directory from which the host runs code), **exactly**:
  `OUTPUT_ROOT` is `~/.local/share/lsn-socle` and `CACHE_ROOT` is `~/.cache/lsn-socle` (mounted read-write), `AWS_DIR` is `~/.config/lsn/aws`, `SECRETS_DIR` is
  `~/.config/lsn/secrets` and `AWS_SSO_CACHE` is `~/.aws/sso/cache` (read-only). These are the defaults; any other value, a directory under one of them too, is
  refused (sixth pass, F2: the container of a run in progress could swap a chosen subdirectory for a link after the check), so no mount is equal to or inside
  another, and `XDG_CACHE_HOME` no longer moves the cache. The directories between each of them and your home (`~/.local`, `~/.local/share`, `~/.cache`,
  `~/.config`, `~/.config/lsn`, `~/.aws`, `~/.aws/sso`) must be yours and not writable by the group or by everyone, and `HOME` may not be inside a directory of
  lsn-socle. `make ee-check` proves the AWS mounts with a fake directory of its own, never `AWS_DIR`. They are written plainly (no `//`, `.` or `..` segment, no `/` at the end), judged by their real path (`realpath`), or that
  of their nearest existing parent, before anything is created and again after, and the real path judged is the one mounted. One that exists must be
  yours, and neither the group nor everyone may write it. None may be the working tree, above it, in a Git repository (a `.git`, or a bare repository:
  `HEAD`, a file or a link, with `objects/` and `refs/`, or a name ending in `.git`), whatever `GIT_*` says, or hold one down to four levels: a mounted
  `.git/hooks` would run on the host what the container writes (the Git directory of a linked work tree, `HEAD` with a `commondir`, counts too). The script
  runs under `umask 077`; the directory of the run and the log of the navigator are in `~/.local/state/lsn-socle` (yours, 0700, not a link, and the log not a
  link), outside every mount. The tools of a release (`git-cliff`, `cosign`) live in `~/.local/share/lsn-socle-tools`, which is never mounted, and each is
  run from a private copy checked against its digest just before. **What a container writes stays untrusted on the host:** never run a program kept in
  the output root or the cache (`make run` warns when the output root holds a `bin/` or a virtual environment); the kubeconfig that the install writes under
  `OUTPUT_ROOT` is written by the container, and a `users[].exec` entry in it would run a command at your next `oc` or `kubectl`: read it before you use it
  (`grep -n 'exec:\|auth-provider' <kubeconfig>` finds none in a kubeconfig of the installer); a container can also plant a `.git` with `core.fsmonitor` in
  `OUTPUT_ROOT`, which a shell prompt that runs `git status` would run when you `cd` there (`safe.directory` does not help: rootless podman makes you the
  owner): do not `cd` into the output root with such a prompt, or check that it holds no `.git` first. **Before this fix** (commits up to the fifth pass of
  round 10), the navigator mounted the tree read-write: run a release (`make changelog`, `make ee-pin`, the signed commit) from a fresh clone, not from one
  that ran `make run` or `make test-*` with an older version. The credential check on the host reads the SSO tokens of `~/.aws/sso/cache`
  (the AWS CLI looks there whatever `AWS_SSO_CACHE` says). The checker's answer is read as a protocol: a line other than
  `FLAG --check`, `FLAG --diff` or one `KUBECONFIG <absolute path>` stops the run.
- **The image.** The image pinned by digest in `ansible-navigator.yml` is the default, and `EE_PUBLISHED` is always read from that file. Another image, for
  example the one built from your tree, runs only when **both** `EE_IMAGE` and `LSN_SOCLE_EE_IMAGE_OVERRIDE=yes` are on the make command line
  (`make run ... EE_IMAGE=localhost/lsn-socle-ee:dev LSN_SOCLE_EE_IMAGE_OVERRIDE=yes`), and the image is printed: it is another collection, without the guard of
  this one. The same names in your environment are ignored, with a warning. `MAKEFLAGS`, `GNUMAKEFLAGS` and `MAKEFILES` of the environment can give make
  variables that look typed: so `scripts/make-run.sh` also reads the command line of the `make` that started it (Linux `/proc`) and runs another image only
  when both words are there as typed, as whole arguments that are assignments and not after an option (not the value of `-o`, `--eval` and the
  like), and when `MAKEFLAGS`, `GNUMAKEFLAGS` and `MAKEFILES` are not in the environment of that make (unset them to try another image); when it cannot
  read them, another image does not run. This checks what the person typed, not who runs: a program named `make` or another Makefile that calls the script passes,
  but only through code the person runs on purpose. The environment cannot pass the check by itself; but the code that a `MAKEFILES` or a `MAKEFLAGS` of
  the environment runs can do anything you can, a `make run` that names another image included. `make run-image` prints what `make run` would give
  the script as the Makefile sees it (not the `/proc` check), and runs nothing; `make test-make` tests this on the host with the real make, `make run` included (with a stub navigator), and CI runs it.
- **What make does with what you type.** Every variable given **on the make command line** is made plain text at the top of the Makefile, so that make never runs a
  command held in it (`make run STEP='...'`, `TOFU='...'`), except the names that start with `MAKE` or `.`, which make keeps for itself: typed, they are
  refused. Every variable of the environment keeps its text too, as an ordinary variable of the Makefile: an assignment of the Makefile with `:=` wins
  over it (an exported `BUILD_DIR` is not what `make clean` removes) and `?=` keeps it; only `make -e` lets the environment win, which is what it asks.
  The names of the variables are read as make reads them. **Residual:** GNU make reads `MAKEFLAGS`,
  `GNUMAKEFLAGS` and `MAKEFILES` of the environment, and a `MAKEFILES` typed on the command line, before the Makefile (a typed `MAKEFILES` is refused
  only after make has read it), and evaluates while it reads the command line the forms `X:=$(shell ...)`, `X::=...`, `X:::=...`, `X!=command`, `--eval`
  and a `$(shell ...)` in the name of a variable: those run what they hold, as typed by you. A `MAKEFLAGS` or `GNUMAKEFLAGS` of the environment runs
  commands by itself the same way (`X:=$(shell ...)`, `--eval=...`): whoever sets your environment runs code as you, and that code can do anything you can. It
  expands the other variables of the environment as it always does: whoever can set the environment of your shell already runs code as you.
- A cloud credential, a pull secret, an SSH key, a token, a kubeconfig or a password. Give the **path** of
  the file in `~/.config/lsn/secrets/`, not its content. AWS credentials come from the AWS profile of the lab (`AWS_PROFILE`, `~/.config/lsn/aws/`), never from the file.
- A value that depends on a run and belongs to the outputs: those go to the output directory.
