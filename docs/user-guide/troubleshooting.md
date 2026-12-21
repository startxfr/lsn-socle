# Troubleshooting

What to do when a step of `make run` stops. It follows the order of the [first run](first-run-aws-ipi.md), and
every entry starts from the message that the code prints.

> **Status: not run yet.** The causes and the fixes come from reading the code of the collection, not from a
> real failure. The messages are quoted from the code, shortened; the wording of OpenTofu, `openshift-install`,
> AWS and Argo CD is theirs and may differ from what is written here. Add what you meet.

## First

- **Stop at the first error.** Read the message, then the table below. Do not re-run a step with other inputs to
  "see what happens": most steps call AWS or write to a cluster.
- **Where the output is.** The error is the last lines on the screen. The log of ansible-navigator is
  `~/.local/state/lsn-socle/ansible-navigator.log`. Everything the roles write is under `~/.local/share/lsn-socle/`
  (`environments/<environment>/` for the state bucket and the DNS zone, `clusters/<cluster>/` for a cluster).
- **A safe step to re-run.** A plan, a check, `output`, `install-config` (before the install), `gitops-render`,
  `port25-render` and `teardown-check` change nothing, so run them again freely. An apply is applied from a saved plan
  only; `destroy-cluster` resumes when you run it again.
- **Never paste a secret** when you ask for help: the kubeconfig, the `kubeadmin` password, the pull secret, the
  content of `install-config.yaml`, an access key, an SSO token. A path is fine.

## Before the playbook starts (`make run`)

| You see | Cause | Do |
|---|---|---|
| `usage: make run PLAYBOOK=<playbook> ENV=<environment file> STEP=<step> ...` | `PLAYBOOK`, `ENV` or `STEP` is missing | Give the three. |
| `no environment file <path>` | `ENV` does not name a file | Check the path. A leading `~` works. |
| `refused: <path> is inside the Git work tree <repo>` | The output directory is in a Git repository (ADR-0004) | Do not set `socle_output_dir` or `socle_state.output_dir` there. The default `~/.local/share/lsn-socle` is fine. |
| `AWS profile '<profile>' has no valid credentials on this host.` | The profile is missing, or its token expired | `aws sso login --profile <profile>` for an SSO profile, then run again. Credentials given only as environment variables are not passed into the container: use a profile. |
| `No AWS config for the lab at <dir>/config. The execution environment sees only that directory, never the whole ~/.aws.` | The lab directory `~/.config/lsn/aws/` does not exist yet (since 2026-12-12 `make run` no longer mounts `~/.aws`) | Create it with the lab profile only: first-run guide, "The AWS profile of the lab" |
| `warning: AWS_PROFILE is not set: an AWS call of this step uses the [default] profile of <dir>/config.` | `AWS_PROFILE` is empty in this shell (for example, the `export` line failed) | `aws configure list-profiles`, then `export AWS_PROFILE=<the lab profile>`. With a profile, `make run` prints `AWS profile <profile>, account <id>`: check the account before you read a plan. |
| `socle_aws.account_id must be the 12 digits of the account, quoted and without dashes` | The ID is copied from the console as `1234-5678-9012`, or is not quoted | Write it as `account_id: "123456789012"`. |
| `<output dir> is outside <root>, the only output directory mounted from the host: its files would be lost with the container` | `socle_output_dir` points outside `~/.local/share/lsn-socle` | Remove the key, or put the directory under that root. |
| `Invalid input: ...` (the cluster name, the target, the state bucket, `tofu_apply_sha256`, the OpenShift version, the replicas) | A key of the environment file is missing or malformed | Read the message to the end: it lists what the step needs. The keys are in the [environment file reference](../environment-file.md). The cluster name is a DNS label of 2 to 19 characters, starting with a letter, without a double dash. `socle_openshift.version` is pinned: `4.22.24`, or `4.22.0-okd-scos.9` for OKD. The control plane has 1 or 3 nodes. |
| `Give STEP=<...> and an environment file with ...` | The step name is wrong for this playbook, or a required key is missing | Use a step of the playbook ([the steps](../environment-file.md#the-steps)) and the keys the message names. |
| `Check mode: inputs of ... are valid; nothing was run.` | You gave `EXTRA=--check` | That is a dry run. Remove it to run the step. |
| `<label>: <dir> can be written by the group or by everyone` (`~/.local`, `~/.local/share`, `~/.config`, `~/.aws` and the like) | Your shell runs with `umask 002` (common with a group of your own per user), so the directories it made are 0775; `make run`, `make test-*` and `ee/pin.sh` refuse a directory that others could replace | `chmod go-w <dir>` for the directory named, then run again; the message names one directory at a time. Nothing is changed for you: it stays refused until you fix it. |
| `PATH holds <dir>, a directory of lsn-socle ...` or `<program> is <path>, in a directory of lsn-socle ...` | A directory or a program in `~/.local/share/lsn-socle`, `~/.cache/lsn-socle`, `~/.config/lsn`, `~/.aws/sso/cache` or `~/.local/state/lsn-socle`: the containers of the runs can write there | Take that directory out of `PATH`, or install the program elsewhere (a package, `~/.local/bin`). Never run a program from those directories. |

## The state bucket and the DNS zone (Part A)

| You see | Cause | Do |
|---|---|---|
| OpenTofu refuses the account, before it creates anything | The credentials are of another AWS account than `socle_aws.account_id` | Check `AWS_PROFILE` and `aws sts get-caller-identity`. The check is meant to stop you. |
| `Refused: no saved plan, run the plan step first` | `apply` without a plan in the work directory | Run the plan step, read it, then apply with its SHA-256. |
| `Refused: the saved plan is not the one whose SHA-256 was given; read the new plan and give its SHA-256` | You ran the plan again, or you gave an old SHA-256 | Every plan overwrites the previous one. Read the plan that is on disk, then give the SHA-256 that the last plan printed. |
| `Invalid input: ... apply needs tofu_apply_sha256` | `SHA=` is missing, or is not 64 hexadecimal characters | Give `SHA=<the value the plan printed>`. |
| `OpenTofu <version> or later is needed` | The image holds an older OpenTofu | Use the published image (`make ee-pull`), or rebuild yours. |
| `The zone must be a sub-zone of its parent: zone_name must end with .<parent_zone_name>.` | `socle_dns.base_domain` is not inside `socle_dns.parent_zone` | `base_domain: lsnsocle.example.org` goes with `parent_zone: example.org`. |
| The DNS plan says `1 to add`, and you expected `2` | `parent_zone` is not set, so OpenTofu does not create the delegation | Set it, or add the NS record by hand at the DNS host of the parent domain. |
| `dig +short NS <base domain>` answers nothing | The delegation is not made yet, or has not spread | Check the NS record in the parent zone against the four name servers of the `output` step. Wait, then check again. The install needs the zone to resolve. |

## The AWS resources of the cluster (B2)

| You see | Cause | Do |
|---|---|---|
| The `plan` of `aws_ipi` fails on the Route 53 zone of the base domain (no matching zone) | The DNS zone does not exist in this account, or `socle_dns.base_domain` has a typo | Do A5 first, or fix the name. The plan is meant to fail early here. |
| The plan wants to change or destroy something you did not touch | The environment file differs from the one of the apply | Stop. Read the plan text. Do not apply a plan that you do not understand. |
| A step cannot read or lock the state | The bucket or the region of `socle_state`, or the profile, is not the one of the bootstrap | Check `socle_state.*` and `AWS_PROFILE` first: they stay the same for the life of the environment. |

## The install (B3)

| You see | Cause | Do |
|---|---|---|
| `Missing <path>: see docs/environment-file.md (socle_secrets).` | The pull secret or the SSH public key is not where `socle_secrets` says | Create the file in `~/.config/lsn/secrets/`, or fix the path. OKD needs no pull secret. |
| `<dir> already holds a cluster (metadata.json). If an install step is running in another terminal, let it finish ...` (`install`) | Most often, the step `install` is already running in another terminal: `openshift-install` wrote `metadata.json` when it started | Let the first one finish (40 to 60 minutes): never start a second install, nor a destroy, on the same directory. `pgrep -af 'openshift-install create'` shows it. If nothing runs, read the next row. |
| `<dir> already holds a cluster (metadata.json): destroy it first, or use another cluster name.` (`install-config` or `install`) | `installer/metadata.json` is still there: a cluster exists, or an install failed after it started | If a cluster exists and you want it gone, run `destroy-cluster`. After a **successful** destroy, `install-config` and `install` work again with the same name: the installer directory is moved to `installer.destroyed-<UTC time>` (its logs and `auth/` are kept), and a copy of `metadata.json` stays next to the outputs for `teardown-check`. After a **failed** install, the copy is made too: tear down with `destroy-cluster` before you retry. If this is a new cluster, use another `socle_cluster_name`. Never delete `metadata.json` by hand while machines may exist: it is how the installer finds them. |
| `No <dir>/install-config.yaml: run the step install-config and read the file first.` | `install` before `install-config` | Run `install-config`, read the file, then `install`. |
| `No checksum for <archive> in <url>/sha256sum.txt.` | The pinned version has no such archive on the mirror (before `2d4597b` this message also came when the checksum was there) | Check `socle_openshift.version` and `distribution`. An OKD version looks like `4.22.0-okd-scos.9`. |
| `<bin> is not <version>.` | The installer found on disk does not report the pinned version | Do not force it, and do not run that file on your workstation: the cache `~/.cache/lsn-socle` is written by the containers of the runs, so a suspect binary there is what a container may have changed. Send lsn-socle the SHA-256 of the file (`sha256sum ~/.cache/lsn-socle/openshift-install/<version>/openshift-install`) and the version you expected; to read its version, run it inside the image: `podman run --rm --network=none --security-opt=label=disable -v ~/.cache/lsn-socle/openshift-install/<version>:/i:ro <image of ansible-navigator.yml> /i/openshift-install version` (no network; and no relabelling of the cache: never add `:z`). |
| `sha256sum.txt of OKD <version> is not signed by <fingerprint>: stop, the download cannot be trusted.` | The signature of the OKD checksum list does not verify | **Stop.** Do not bypass it. Report it: either the release is badly signed or the download was altered. |
| `sha256sum.txt of OpenShift <version> is not the text signed by <fingerprint>: stop, the download cannot be trusted.` | The inline signature of the mirror's checksum list is not valid for the pinned Red Hat key, or the list that was downloaded is not the signed text | Stop. Do not install: run it again in a few minutes in case a download was cut; if it fails again, report it with the version. This happens only for a version that the execution environment does not already hold |
| `The installer is fetched for Linux x86_64 or aarch64 only.` | Another architecture | Run from a Linux x86_64 or aarch64 workstation. |
| `openshift-install create cluster failed. Full log: <dir>/.openshift_install.log`, then `A failed install can leave machines that cost money: tear down with the step destroy-cluster before retrying.`, then the last lines of the log | The installer failed: quota, a policy, the zone, a timeout | Read the lines, then the full log. **Tear down with `destroy-cluster` before you retry.** The excerpt leaves out every line with `password`, `passwd`, `pull secret`, `auths`, `token`, `bearer` or `kubeadmin`, and keeps at most 30 lines; read the full log yourself, and do not paste it. |
| The install is long and silent | The installer prints little | It takes about 40 to 60 minutes. `tail -f ~/.local/share/lsn-socle/clusters/<cluster>/installer/.openshift_install.log` in another terminal. |
| The install fails on a quota, a limit or a permission | The AWS account | Read the quota checks of [B1](first-run-aws-ipi.md#b1-before-the-first-cluster). Raise the quota or use another region, then tear down and start again. |

## Checks (B4, B5)

| You see | Cause | Do |
|---|---|---|
| `No kubeconfig at <path>: install the cluster first, or set socle_kubeconfig.` | The step needs a cluster and finds no kubeconfig | The default is `<output dir>/installer/auth/kubeconfig`. For a cluster that `aws_ipi` did not install, give `KUBECONFIG_FILE=<path>`. |
| `Failed checks: <names>` after the report | One or more checks are `FAIL` | Read `check-report.txt`: each line is `PASS`, `WARN` or `FAIL`, with a detail. Fix the `FAIL`s. The second check overwrites the first report. |
| `WARN` on user workload monitoring | Not enabled on a fresh cluster | Not a failure. It matters when you want the metrics of the apps. |
| `FAIL` on `Nodes Ready`: `<n> of <n> Ready, <k> schedulable, <e> expected` | Fewer nodes than `control_plane_replicas` plus `compute_replicas`, a node not Ready, or no node that accepts pods (cordoned, or tainted `NoSchedule`: on a compact cluster the control plane did not become schedulable). A `WARN` is more nodes than expected, or a node that does not accept pods | `oc get nodes`, then `oc get schedulers.config.openshift.io cluster -o jsonpath='{.spec.mastersSchedulable}'`. Wait for a node that is still joining; for a compact cluster that stays unschedulable, report it with those outputs |
| `WARN` on capacity | The nodes together have less than 15 vCPU and 55 GiB allocatable | The suite needs that much on a single node. Use a bigger instance type or a compact cluster. |
| `FAIL` on a CRD, the SCC `lsn-opensearch` or the `SuitePlatform` | Day 2 is not done, or not finished | Run `gitops`, wait for the Applications, then `check` again. |
| `WARN` on Argo CD Applications: `OutOfSync after a sync that Succeeded (a field the API server changes): <names>` | The last sync of these Applications succeeded, but the API server stores an object differently from the chart (defaulting, sorting), so Argo CD still sees a difference. Known: `lasuite-opensearch-app`, the SCC `lsn-opensearch` of `cluster-opensearch` 21.3.430 (the order of `volumes`, `userNamespaceLevel`); a chart fix is asked | Not a failure. To see which objects differ: `oc -n openshift-gitops get application <name> -o jsonpath='{range .status.resources[?(@.status!="Synced")]}{.kind}/{.name}{"\n"}{end}'`. Report a new one. |
| `FAIL` on Argo CD Applications: `not Healthy, or not Synced after a sync that Succeeded: <names>` | An Application is not `Healthy`, or its last sync did not succeed. An Application can show `Healthy` while its sync failed: the objects it could not create are not counted | Read its last operation, as the next section says. |
| `FAIL` on Applications without secret-like names: `<namespace>/<application>: <where> <path>` | An Argo CD Application carries a password, token or key in its Helm parameters, values, `valuesObject`, plugin env or jsonnet variables (the older bootstrap Applications of the lab did, as plain parameters). The check prints where, never the value. | Rotate the credential, then move it out of the Application (a Secret that the chart reads by name). A key that holds only the name of a Secret (`s3SecretName`, `credentialsSecretRef.name`) is accepted. `the check could not run` means the script failed (input not JSON, PyYAML missing): fix that, it is not a PASS. |
| `Invalid input: the scope is cluster or day2, ...` | The `check` playbook got another step | Use `STEP=cluster` or `STEP=day2` with `PLAYBOOK=check`, or `check-cluster` and `check` with `aws_ipi`. |

## Day 2 (B5)

| You see | Cause | Do |
|---|---|---|
| `Invalid input: the root Application must not take an app name (...) nor <suite>-valkey-*, its AppProject must not be lasuite ... and each secret needs name, namespace and env_file.` | A reserved name, a missing chart version, or an incomplete `socle_gitops.secrets` entry | Fix the key the message names. The reserved names protect Argo CD from taking over the apps ([ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)). |
| `Refused before anything is applied. Namespaces made by another user, or by the chart without the marker of this role: <names> ...` | A namespace that Argo CD will manage exists and was not created by this role (it has no marker, or its requester is a user that is not an administrator), is being deleted, vanished, or is not the object the first check saw; or a role binding names a subject that is not an administrator or the platform. Nothing was written. | Read the line that is not `none`. A namespace of an earlier release: [Namespaces of an earlier release](../environment-file.md#namespaces-of-an-earlier-release). Being deleted: wait, run `apply` again. A user who is an administrator: add them to `socle_gitops.namespace_admins`. |
| `<chart> <version> has no <values file>: pin a version that ships it.` | The chart version does not contain the values file of the two passes | Remove `socle_gitops.argocd_chart_version` to use the default, `21.3.502`, or pin a version that ships the file. |
| `ArgoCD openshift-gitops/openshift-gitops belongs to the Helm release <name>, not lsn-socle-argocd` | Another Helm release installed the Argo CD instance | Stop and report it: the role does not take an instance that another release owns. |
| After `helm uninstall lsn-socle-argocd`, an `openshift-gitops` ArgoCD is back, with the default settings | The release owned the instance, so the uninstall deleted it; the GitOps operator then recreates a default one, without the settings of `values-lasuite-gitops.yaml` (the health checks the sync waves need) | Expected. Run `gitops` again: it takes the new instance over and restores those settings. |
| The wait for the default Argo CD instance fails | The GitOps operator did not create `openshift-gitops` (for example, an adopted operator with the default instance disabled) | `oc -n openshift-gitops get argocd`. Report it with the Subscription of the operator. |
| `<output dir> is outside the output root mounted from the host: its files would be lost.` | `socle_output_dir` outside `~/.local/share/lsn-socle` | As above. |
| The step waits, then fails after about 30 minutes | Each wait is 120 tries, 15 seconds apart, so up to 30 minutes. Day 2 has several in a row (the GitOps CSV, the `ArgoCD` CRD, the ArgoCD instance, the Applications, the `SuitePlatform`): one of them did not reach its state in time | In another terminal, with the kubeconfig of the cluster: `oc get csv -A`, `oc -n openshift-gitops get applications`, `oc get suiteplatform`. For the Applications, the step prints the state of each one that is not done (see above). Then run `gitops` again: it adopts what is there. |
| The last operation of an Application says `... is forbidden: User "system:serviceaccount:openshift-gitops:openshift-gitops-argocd-application-controller" cannot <verb> resource "<resource>" ...` | Argo CD lacks the right to write that kind ([ADR-0009](../adr/ADR-0009-argo-cd-rights-for-la-suite.md)). In a La Suite namespace, the namespace may not carry `argocd.argoproj.io/managed-by` yet (a `cluster-argocd` before the release that sets it) | Report the resource and the namespace. Do not bind `cluster-admin` to the controller, except on a throwaway cluster to finish a test, and say so in the run's record. Once the right exists, start a new sync [that keeps its syncOptions](#start-a-new-sync-of-an-application). |
| `refused: ... failed: Error: openpgp: signature made by unknown entity` or `refused: the key file ... is not the single key ...` (`gitops`, before anything is applied) | A chart of the helm-repository is not signed by the pinned "Startx DevTeam" key, or the key file is not that key | Stop, do not apply. Check the version you pinned and run it again; if it persists, report the chart and version: a chart that was uploaded again, or signed by another key, must be understood first. `socle_gitops.chart_key_file` and `chart_key_fingerprint` exist for a repository signed with another key, and nothing switches the check off |
| `Applications not done after the wait: <names>`, after one line per Application: its sync status, its health, `operation <phase>:` and the message of its last operation | These Applications are not `Healthy`, or their last sync did not succeed. An Application whose sync failed 10 times (the retry limit of the charts) stays `Failed` and does not sync again by itself, even when the cause is gone | Read the message: it names the object and the reason. Fix the cause, then start a new sync [that keeps its syncOptions](#start-a-new-sync-of-an-application), and run `gitops` again: it adopts what is there. |
| `metadata.annotations: Too long: may not be more than 262144 bytes` on a `CustomResourceDefinition` | The sync applied the CRD on the client side. The charts set `ServerSideApply=true` on the Applications whose CRDs are that large; a sync started by hand without the syncOptions of the Application does not use them | Start a new sync [that keeps its syncOptions](#start-a-new-sync-of-an-application). |
| `Day 2 on OKD is not supported yet: the GitOps operator and the other Red Hat operators are not in the OKD catalogs` (`gitops`) | `socle_openshift.distribution: okd`: pass 1 would install a Subscription to a package that OKD does not have | Expected until the OKD variants of the charts exist ([ADR-0010](../adr/ADR-0010-compact-cluster-and-okd-on-aws.md)). `gitops-render` works. Install the cluster and run `check-cluster` |
| An OpenShift GitOps operator was already on the cluster | Normal | The role adopts it and creates no second `Subscription`. |

### Start a new sync of an Application

A refresh does not restart a sync that failed: start a new sync operation. Give it the `syncOptions` of the Application
(`ServerSideApply=true`, for example), or it applies on the client side. With the kubeconfig of the cluster:

```sh
app=<the Application>
opts=$(oc -n openshift-gitops get application "$app" -o jsonpath='{.spec.syncPolicy.syncOptions}')
echo "$opts"   # a JSON list, for example ["CreateNamespace=false","RespectIgnoreDifferences=true","ServerSideApply=true"]
oc -n openshift-gitops patch application "$app" --type merge \
  -p "{\"operation\":{\"initiatedBy\":{\"username\":\"$USER\"},\"sync\":{\"syncOptions\":${opts:-[]}}}}"
```

It writes only that Application's `operation`; Argo CD syncs to the revision the Application already targets. With the
`argocd` CLI logged in, `argocd app sync openshift-gitops/<the Application>` does the same. Never sync with
`{"operation":{"sync":{}}}` alone: it drops the syncOptions.

## Port 25 test (B6)

| You see | Cause | Do |
|---|---|---|
| `Invalid input: apply needs the client address as a narrow IPv4 CIDR (/24 to /32): EXTRA='-e socle_test_source_cidr=<your public IP>/32' (never 0.0.0.0/0).` | The address is missing, is IPv6, or is too wide | Give your public IPv4 as `/32`. It goes on the command line, never in a file. |
| The `read` step waits for the load balancer, then stops | The NLB takes a few minutes to get an address | Run `port25-read` again. |
| `nc` to port 25 hangs, port 8025 answers | Your network or your provider blocks outbound port 25 | Expected on many networks: use 8025, which reaches the same server. |
| A Service or a namespace `lsn-nlb-test` remains | The test was not deleted | `port25-delete`. Do it before the teardown. |

## The teardown (B7)

| You see | Cause | Do |
|---|---|---|
| `Invalid input: ... destroy needs EXTRA='-e openshift_install_confirm_destroy=<the cluster name>'.` | The confirmation is missing or wrong | Type the exact cluster name: `EXTRA='-e openshift_install_confirm_destroy=<cluster>'`. It is typed on purpose. |
| `No cluster in <dir> (no metadata.json).` | There is nothing to destroy in this output directory | Check `socle_cluster_name` and the output directory. Do not look for a cluster by hand until you know which one you mean. |
| `openshift-install destroy cluster failed: run the step again (it resumes).` | A resource is slow to delete, or a dependency is left | Run `destroy-cluster` again, as it says: the installer directory stays in place until the destroy succeeds. If it keeps failing, read the excerpt and the full log. |
| `Could not find or access '<dir>/installer/metadata.json'` at `Keep the metadata next to the outputs`, right after `Destroy the cluster` reported `changed` | A defect of the images up to `devel-ed3b1013f06a`: the copy ran after the destroy, and a successful `openshift-install destroy cluster` removes `metadata.json` itself. **The destroy succeeded.** | Go on with `destroy-plan`: `teardown-check` reads the copy that `install` kept next to the outputs (`<output dir>/metadata.json`). The installer directory was not set aside: once `teardown-check` passes, delete `<output dir>/installer` too, as you would `installer.destroyed-*` (its `auth/` holds the kubeconfig and the kubeadmin password). Later images copy the metadata before the destroy. |
| `destroy-plan` wants to destroy more than the plan of B2 created | Something else is in the state of the cluster | Stop and read the plan. |
| `Not clean: <names>. The tagging API can lag a few minutes after a teardown: run the step again before you look for leftovers.` (`teardown-check`) | A check is `FAIL`: resources still tagged `lsn-socle=<cluster>` or with the installer tag, records of the cluster left in the zone, or the environment zone or its delegation is gone | Wait a few minutes and run `teardown-check` again. An EC2 resource that EC2 no longer knows is not counted: the detail names it as `listed by the tagging index only` (a deleted VPC endpoint stayed listed for hours after the first teardown). If it still fails, the detail says what is left: check it first, read-only (for example `aws ec2 describe-vpc-endpoints --vpc-endpoint-ids <id>`), then delete it, with care, in the AWS console. |
| `WARN`: `no metadata.json: the installer tag was not checked` | The infrastructure ID is not available: no `metadata.json` in the output directory | The installer tag was not checked. If you have the infrastructure ID, check by hand ([B7](first-run-aws-ipi.md#b7-teardown-in-this-order)). |
| `FAIL`: `missing: the environment lost its zone` | The environment zone is gone | Do not run another step. Read the plan or the console, and report it: the environment must outlive the clusters. |
| `FAIL` on the delegation: `missing`, or `parent zone not found` | The NS record in the parent zone is gone, or the parent zone was not found by name | Do not run another step. Check the parent zone and its NS record in the console, then report it. |
| `installer.destroyed-<UTC time>` directories stay in the output directory after a teardown | A successful `destroy-cluster` keeps the installer directory for its logs; its `auth/` still holds the kubeconfig and the kubeadmin password | Once `teardown-check` passes, delete them: `rm -rf <output dir>/installer.destroyed-*`. Keep one only while you still need its logs. |

## When you ask for help

Give, and nothing more:

- the step and the command, with the environment file (it holds no secret);
- the last 30 lines of the output, and the summary line of the last plan;
- the report (`check-report.txt` or `teardown-report.txt`);
- the version of the image: `make ee-check`.

Never give the kubeconfig, the `kubeadmin` password, the pull secret, `install-config.yaml`, the SSH private key, an
access key, a token, or the full installer log.
