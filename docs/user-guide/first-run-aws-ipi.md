# First run: an OpenShift single node on AWS (IPI)

> **Status: not run yet.** These steps follow the code of the collection; nobody has run them end
> to end. They become WP-0001 T3 (the state bucket) and T7 (the first cluster). Report what differs.

This page takes you from an empty AWS account to one OpenShift cluster on a single node, installed with
the OpenShift installer (IPI), checked, and torn down. It is the first run of `lsn-socle`
([WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md)); the terms are in the [glossary](../glossary.md).

**You run every step yourself.** Each one calls AWS or writes to a cluster, so an automated session never
does ([ADR-0004](../adr/ADR-0004-secrets-and-who-runs-what.md)). Every playbook runs in the execution
environment through `make run`, from the root of your clone of `lsn-socle`
([ADR-0006](../adr/ADR-0006-execution-environment-and-ansible-navigator.md)). The steps of each playbook are
described in [environment-file.md](../environment-file.md#the-steps).

The values below are placeholders: `<lab account id>`, `<lab profile>` and the domain `socle.example.org`
stand for yours.

| Part | What | How often |
|---|---|---|
| A | The environment: tools, image, state bucket, DNS zone | once per environment |
| B | One cluster: AWS resources, install, checks, day 2, teardown | once per cluster |

**You need:** an AWS account and a profile that can create IAM, S3, EC2, Route 53 and load balancers in one
region; a domain that you can delegate a sub-zone of; a Red Hat account for the pull secret; Podman; about
$4 for a three-hour run ([cost](#b8-cost)).

## Part A: the environment

### A1. Tools on the workstation

Podman is needed (the execution environment is a container image). Then:

```sh
python3.11 -m pip install --user "ansible-navigator==26.11.1" "ansible-builder==3.2.0"
which ansible-builder ansible-navigator     # both must be in ~/.local/bin
```

### A2. The execution environment

```sh
cd <clone of lsn-socle> && git switch devel && git pull --ff-only
make ee-pull       # the published image, pinned by digest in ansible-navigator.yml (about 1.7 GB, once)
make ee-check      # ansible-core 2.22, the collection, kubernetes.core, OpenTofu, oc, openshift-install,
                   # helm, aws-cli, Python 3.14, and at the end "AWS profile mounts: ok"
```

`make run` also pulls the pinned image by itself when it is missing. `make ee-build` builds the image
from your tree instead, for a change not yet published: `make run EE_IMAGE=localhost/lsn-socle-ee:dev …`.
The steps use the tools of the image,
not those of the workstation; the read-only checks of this page (`aws`, `dig`, `nc`, `jq`) use your own.

### A3. The environment file

Outside every repository, for example `~/.config/lsn/environments/lab.yml` (directory 700, file 600).
Every key is in the [environment file reference](../environment-file.md); this page adds the keys as a step
needs them.

```yaml
---
socle_environment: lab
socle_aws:
  account_id: "<lab account id>"            # 12 digits, without the dashes of the console
  region: eu-north-1
socle_state:
  bucket: <globally unique bucket name>     # for example startx-lsn-socle-state-lab
  region: eu-north-1
```

No secret goes in it. Then, in the shell that runs the steps (`E` is the path of the file, used by every
command below):

```sh
E=~/.config/lsn/environments/lab.yml
export AWS_PROFILE=<lab profile>
export AWS_CONFIG_FILE=~/.config/lsn/aws/config AWS_SHARED_CREDENTIALS_FILE=~/.config/lsn/aws/credentials
aws sso login --profile <lab profile>                       # only for an SSO profile
aws sts get-caller-identity --query Account --output text  # must print <lab account id>
make run PLAYBOOK=state_bucket ENV=$E STEP=bootstrap-plan EXTRA=--check   # dry run, no AWS call
```

`make run` checks the profile on the host first, prints `AWS profile <profile>, account <id>`, and stops if its
credentials are missing or expired. Without `AWS_PROFILE` it warns that the `[default]` profile of the lab config is used:
set it.

**The AWS profile of the lab.** The execution environment sees only a directory made for the lab,
`~/.config/lsn/aws/`, never the whole `~/.aws/` (whose profiles may belong to other accounts), and it stops with a
message if `config` is not there. Create it once, by hand, with the lab profile only:

1. `mkdir -p ~/.config/lsn/aws && chmod 700 ~/.config/lsn/aws`.
2. `config`: copy from `~/.aws/config` the block of the lab profile (`[profile <name>]`, or `[default]`) and, for an SSO
   profile, the `[sso-session <name>]` block it names. Nothing else.
3. Only for a profile of static keys: `credentials`, with the one block of that profile copied from
   `~/.aws/credentials`, then `chmod 600` on it. An SSO profile needs no `credentials` file. `make run` still requires
   `config` to exist, so a static-key profile that lives only in `credentials` gets a `config` with just its section
   (`[default]` or `[profile <name>]`, and a `region = ...` line if you want one): an empty section is enough.
4. For an SSO profile, log in with the lab files, so that the cache is filled:
   `AWS_CONFIG_FILE=~/.config/lsn/aws/config aws sso login --profile <lab profile>`.

What the container gets, read-only: that directory, and `~/.aws/sso/cache/`. The cache holds the short-lived tokens of
**every** SSO session of the workstation (the AWS CLI keeps it there whatever `AWS_CONFIG_FILE` says); it is the one
trade-off left ([ADR-0006](../adr/ADR-0006-execution-environment-and-ansible-navigator.md)). `make ee-check` proves
the mounts offline with a fake profile. The values stay in your files: nobody else copies them.
The account in the environment file must be the account of the profile: the OpenTofu provider refuses any
other, before it creates anything.

### A4. The state bucket (ADR-0003)

It creates one S3 bucket, which keeps the OpenTofu state of everything that follows: 7 resources, all
`create`, tagged `lsn-socle-environment=lab`. Every apply is of a **saved plan**: the plan step prints a
SHA-256, and the apply step takes it as `SHA=`, so only the plan that you read is applied.

1. `make run PLAYBOOK=state_bucket ENV=$E STEP=bootstrap-plan`
   expect `7 to add, 0 to change, 0 to replace, 0 to destroy`; read the plan text it names, in
   `~/.local/share/lsn-socle/environments/lab/tofu/targets/state-bucket/lsn-socle.tfplan.txt`.
2. `make run PLAYBOOK=state_bucket ENV=$E STEP=bootstrap-apply SHA=<the SHA-256 printed by step 1>`
3. `make run PLAYBOOK=state_bucket ENV=$E STEP=migrate` (the state moves into the bucket)
4. `make run PLAYBOOK=state_bucket ENV=$E STEP=plan`: expect `0 to add`; do not apply it.

Check, read-only:

```sh
aws resourcegroupstaggingapi get-resources --region eu-north-1 \
  --tag-filters Key=lsn-socle-environment,Values=lab --query 'ResourceTagMappingList[].ResourceARN'   # one bucket
aws s3 ls s3://<bucket>/environment/                                                                 # state-bucket.tfstate
```

Undo, only while no cluster uses it: `prevent_destroy` stops OpenTofu, so empty and delete the
bucket in the AWS console, then remove `~/.local/share/lsn-socle/environments/lab/`.

### A5. The DNS zone

The base domain of the clusters is a sub-zone delegated from your domain: a cluster is
`<cluster>.<base domain>`, and its apps `apps.<cluster>.<base domain>`. The STARTX lab uses the
sub-zone `lsnsocle.startx.fr` of `startx.fr` (WP-0001 decision table); this page keeps `socle.example.org`
and `example.org`. Add to the environment file:

```yaml
socle_dns:
  base_domain: socle.example.org
  parent_zone: example.org          # only when the parent zone is in Route 53 in the same account
```

With `parent_zone`, OpenTofu looks the parent zone up by name at plan time (its ID is never written
anywhere) and creates the delegation itself: **one NS record, and nothing else, in the parent zone**.
The module refuses a sub-zone that is not inside its parent, never takes over an existing record, and
is tested offline for that (`make tofu-test`). The parent zone may be a production zone, so read the
plan before you apply it.

1. `make run PLAYBOOK=dns_zone ENV=$E STEP=plan`. Expect exactly `2 to add` with `parent_zone` (the zone,
   and one record `socle.example.org` of type `NS` in the parent zone), or `1 to add` without it. Read the
   plan text: no other record of the parent zone may appear.
2. `make run PLAYBOOK=dns_zone ENV=$E STEP=apply SHA=<sha>`
3. `make run PLAYBOOK=dns_zone ENV=$E STEP=output`: four name servers.
4. **Without `parent_zone` only:** at the DNS host of the parent domain, add the record
   `socle.example.org. NS` with those four servers.
5. Wait until `dig +short NS socle.example.org` answers with the four servers. Do not go on before: the
   install needs the zone to resolve.

To read the parent zone's ID, if you ever need it:
`aws route53 list-hosted-zones-by-name --dns-name example.org --query 'HostedZones[0].Id'`.
The DNS zone is never destroyed by a teardown (`prevent_destroy`); the delegation record is its only
resource in the parent zone, and the state of this root holds nothing else of the parent.

## Part B: one cluster

### B1. Before the first cluster

- AWS quotas in the region, read-only (the AWS CLI of the execution environment, or your own):

  ```sh
  aws service-quotas get-service-quota --region eu-north-1 --service-code ec2 --quota-code L-1216C47A --query Quota.Value
  aws ec2 describe-addresses --region eu-north-1 --query 'length(Addresses)'
  aws ec2 describe-vpcs --region eu-north-1 --query 'length(Vpcs)'
  ```

  You need 20 free vCPU of standard instances (16 for the node, 4 for the bootstrap machine during
  the install), 3 free Elastic IPs (one NAT gateway per zone) and one free VPC.
- No other cluster in the region (the first step of every cluster run). Run, with your AWS profile and the exact name of the
  cluster that may stay (the lab cluster, if one runs in that region), **as is, not in a pipe** (a pipe hides its exit code):

  ```sh
  sh scripts/no-other-cluster.sh --dry-run --keep-cluster <name> eu-north-1      # prints the calls, runs none
  AWS_PROFILE=<profile> sh scripts/no-other-cluster.sh --keep-cluster <name> eu-north-1
  ```

  It only reads (`describe-*` calls of EC2, ELBv2 and ELB, with `--profile` and `--region`, `aws` found on the absolute
  entries of `PATH` and run with an empty environment) and counts as another cluster every instance, Elastic IP, NAT gateway,
  VPC or load balancer with a mark of a cluster (`kubernetes.io/cluster/*`, the EKS, eksctl, Cluster API, ROSA and cloud
  provider keys, the `lsn-socle` tag, a Name that starts with `lsnsocle-`), also while it is being destroyed, and every VPC
  that is not the default one. Only the cluster named by `--keep-cluster` is spared: its installer ids
  `<name>-<5 characters>`, and the marks (EKS, eksctl, Cluster API, ROSA, cloud provider, `lsn-socle`) whose value is
  exactly `<name>`; when there is more than one install or VPC of it, an earlier one is left: it refuses. The name is the
  cluster name: 2 to 19 characters, starting with a letter, without a double dash (the installer cuts longer names). Without `--keep-cluster` every cluster counts.
  A reserved Elastic IP or an instance without those marks is not a cluster. It prints no tag value, identifier or
  address, and names no cluster but the ones of this repository (`lsnsocle-...`); the profile is masked when it holds a
  number of 3 digits or more. Exit 0 `PASS`, 1 `REFUSED` (destroy that cluster first, B7), 2 when it could
  not judge (no profile, credentials or an endpoint set in the shell, a failed call, an answer without its list, truncated
  or of an unknown shape): only a `PASS` lets the run start.
- Inputs in `~/.config/lsn/secrets/` (directory 700, files 600):
  - `pull-secret.json`, from the Red Hat console;
  - an SSH key: `ssh-keygen -t ed25519 -N '' -f ~/.config/lsn/secrets/lsn-socle-ssh`.
- The cluster in the environment file:

  ```yaml
  socle_cluster_name: lsnsocle-t1
  socle_openshift:
    version: 4.22.24                    # OpenShift (OCP). A single node by default: m6i.4xlarge, 250 GiB gp3, 6000 IOPS
  socle_secrets:
    pull_secret: ~/.config/lsn/secrets/pull-secret.json
    ssh_public_key: ~/.config/lsn/secrets/lsn-socle-ssh.pub
  socle_suite_s3:
    sets:
      suite:
        bucket_prefix: <unique prefix>  # for example startx-lsnsocle-t1
    force_destroy: true                 # a throwaway run
  ```

  The shape, the instance types and the volume have defaults per shape (a single node here), so this file
  sets none of them: see [the cluster keys](../environment-file.md#the-cluster).

### B2. The AWS resources of the cluster

1. `make run PLAYBOOK=aws_ipi ENV=$E STEP=plan`: expect `22 to add`:
   - 3 suite buckets with 6 resources each (bucket, ownership, public access block, encryption,
     lifecycle, TLS policy);
   - 2 CORS configurations (drive and messages);
   - the IAM user `lsnsocle-t1-suite-s3` and its policy.

   The plan fails early if the DNS zone is missing. Read the plan text it names, as in A4.
2. `make run PLAYBOOK=aws_ipi ENV=$E STEP=apply SHA=<sha>`
3. The access key of the suite, straight into a local file, never displayed (OpenTofu does not create it, so
   that it does not end up in the state):

   ```sh
   ( umask 077; aws iam create-access-key --user-name lsnsocle-t1-suite-s3 \
       --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
     | awk '{print "AWS_ACCESS_KEY_ID="$1; print "AWS_SECRET_ACCESS_KEY="$2}' > ~/.config/lsn/secrets/lsnsocle-t1-s3.env )
   ```

### B3. The install

1. `make run PLAYBOOK=aws_ipi ENV=$E STEP=install-config` (no cloud call). Read
   `~/.local/share/lsn-socle/clusters/lsnsocle-t1/installer/install-config.yaml`: the name, the base
   domain, 1 control plane node `m6i.4xlarge`, 0 workers, the region, the tag `lsn-socle: lsnsocle-t1`.
   It holds the pull secret: never share it.
2. `make run PLAYBOOK=aws_ipi ENV=$E STEP=install`: about 40 to 60 minutes. Follow it with
   `tail -f ~/.local/share/lsn-socle/clusters/lsnsocle-t1/installer/.openshift_install.log`.
   At the end, the kubeconfig is `installer/auth/kubeconfig` and the `kubeadmin` password is in
   `installer/auth/kubeadmin-password`; neither goes into a chat. Do not stop the instance in the
   first 24 hours: the first certificate rotation happens then.

### B4. Checks of the cluster

`make run PLAYBOOK=aws_ipi ENV=$E STEP=check-cluster`: the 8 checks of the cluster (version, operators,
nodes, capacity, storage, router, catalogs). Read-only: it reads no Secret. Expect no `FAIL`; read every
`WARN`. The report is in `~/.local/share/lsn-socle/clusters/lsnsocle-t1/check-report.txt`; **the next check
overwrites it**, so copy it if you want to keep it.

### B5. Day 2

The step installs `cluster-argocd` 21.3.513 (the two passes) and the root of chart `suite` 21.3.509 (read the versions of the operator and of the Suite in the chart before a run)
([ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)). Add:

```yaml
socle_gitops:
  argocd_chart_version: "21.3.513"
  root_chart_version: "21.3.509"
  platform_namespace: lasuite-dev
  suite_namespace: lasuite-dev-allinone
  suiteplatform: {name: dev}
  secrets:
    - {name: lasuite-s3, namespace: lasuite-dev-allinone, env_file: ~/.config/lsn/secrets/lsnsocle-t1-s3.env}
```

1. `make run PLAYBOOK=aws_ipi ENV=$E STEP=gitops-render`, then read
   `~/.local/share/lsn-socle/clusters/lsnsocle-t1/gitops/*.yaml`.
2. `make run PLAYBOOK=aws_ipi ENV=$E STEP=gitops`: the GitOps operator, Argo CD, the Secret, the root
   Application; it waits for every Application `Healthy` and synced (a drift after a successful sync is a WARN) and the `SuitePlatform`
   `Available` (about 15 to 30 minutes).
3. `make run PLAYBOOK=aws_ipi ENV=$E STEP=check`: the 8 checks of the cluster plus those of day 2 (user workload
   monitoring, the SCC, the CRDs, the Argo CD Applications, the `SuitePlatform`). Expect no `FAIL`; read every
   `WARN` (for example, user workload monitoring that is not enabled). Same report file as B4.

When the `SuitePlatform` is `Available`, the cluster is ready for `lsn-operator`: deploying a `Suite` is the
[user guide of the operator](https://github.com/startxfr/lsn-operator/blob/main/docs/user-guide/getting-started.md).

### B6. Optional: inbound port 25 through the load balancer

It tests the path that Messages needs for inbound mail: a throwaway server behind an AWS network load
balancer, open to **your address only** (`socle_test_source_cidr`, given on the command line, never in a
file). The `port25-render` step writes the manifests without calling the cluster.

```sh
make run PLAYBOOK=aws_ipi ENV=$E STEP=port25-apply EXTRA="-e socle_test_source_cidr=<your public IP>/32"
nc <NLB hostname printed> 8025      # and 25 if your network lets outbound 25 out:
                                    # "220 lsn-nlb-test ready", then "peer=<your address>"
make run PLAYBOOK=aws_ipi ENV=$E STEP=port25-delete
```

### B7. Teardown, in this order

1. `port25-delete`, if B6 ran.
2. `make run PLAYBOOK=aws_ipi ENV=$E STEP=destroy-cluster EXTRA='-e openshift_install_confirm_destroy=lsnsocle-t1'`
   (10 to 20 minutes; the installer removes what it and the cluster created).
3. `make run PLAYBOOK=aws_ipi ENV=$E STEP=destroy-plan`: expect `22 to destroy`; read it. Then
   `make run PLAYBOOK=aws_ipi ENV=$E STEP=destroy-apply SHA=<sha>`.
4. Keep the state bucket and the DNS zone: they belong to the environment.
5. `rm ~/.config/lsn/secrets/lsnsocle-t1-s3.env`: that key no longer exists.

Verify that nothing is left, in one step: `make run PLAYBOOK=aws_ipi ENV=$E STEP=teardown-check` (read-only;
PASS means the cluster is gone and the DNS zone with its delegation is intact; the report is
`teardown-report.txt` in the output directory). Once it passes, delete the kept installer directories:
`rm -rf ~/.local/share/lsn-socle/clusters/lsnsocle-t1/installer.destroyed-*`. Their `auth/` still holds the
kubeconfig and the kubeadmin password of the destroyed cluster.

What a run leaves on the workstation, and what is sensitive in it (the role makes the installer directory readable by your user only, but a
copy that you made, or a directory of an older release, keeps its own mode): in `<output dir>/installer/`, `auth/` (kubeconfig and kubeadmin
password), `.openshift_install_state.json` (certificates and keys), the installer log, and `install-config.yaml` until the installer consumes it;
`installer.destroyed-*` next to it (the same, for a destroyed cluster); `install-config.yaml.kept` of an older release (it held the full pull
secret; the current one is redacted); the result files of an asynchronous task in `~/.ansible_async/` if the directory exists. Remove them with
fixed paths, after the teardown check passes, and look at the list before you run `rm`.

By hand, the same checks are, read-only (the tagging API can lag a few minutes):

```sh
aws resourcegroupstaggingapi get-resources --region eu-north-1 \
  --tag-filters Key=lsn-socle,Values=lsnsocle-t1 --query 'ResourceTagMappingList[].ResourceARN'          # []
INFRA=$(jq -r .infraID ~/.local/share/lsn-socle/clusters/lsnsocle-t1/metadata.json)
aws resourcegroupstaggingapi get-resources --region eu-north-1 \
  --tag-filters Key=kubernetes.io/cluster/$INFRA,Values=owned --query 'ResourceTagMappingList[].ResourceARN'  # []
aws route53 list-resource-record-sets --hosted-zone-id <zone id> \
  --query "ResourceRecordSets[?contains(Name,'lsnsocle-t1')].Name"                                       # []
```

### B8. Cost

On demand, in eu-north-1, rough (confirm with the AWS calculator):

| Item | Per hour |
|---|---|
| `m6i.4xlarge` | about $0.75 to 0.85 |
| 3 NAT gateways | about $0.15 |
| Load balancers (API ×2, router) | about $0.08 |
| EBS, 250 GiB gp3 with 6000 IOPS | about $0.05 |
| Public IPv4 addresses | about $0.04 |
| **Total** | **about $1.1 to 1.3** |

A three-hour run costs about $4 and a full day about $30. The bootstrap machine costs a few cents
during the install.

### If a step fails

Stop and keep the output; the [troubleshooting page](troubleshooting.md) lists the messages of each step. Do not re-run an apply with another plan: a plan is applied only with its own
SHA-256. A failed install can leave machines that cost money: tear down as in B7 before you try again.

### What to report

- the summary line of every plan and apply;
- the end of the install: its duration, no credential;
- the check report (and the first one, if you copied it);
- the output of the three teardown listings.
