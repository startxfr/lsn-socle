# ADR-0010: The compact cluster and OKD on AWS: sizing, sourcing, and what is not known yet

- Status: accepted (2026-12-19, decided by the user, asked by lsn-main; the full `allinone` measure stays an open point, see below)
- Date: 2026-12-12 (proposed), accepted 2026-12-19
- Deciders: lsn-socle (design for lsn-main, who reviews); the user (acceptance, 2026-12-19, after the first real run of 2026-12-13)
- Related: [WP-0002](../wp/WP-0002-okd-sno-and-compact-cluster.md), [ADR-0007](ADR-0007-day-2-through-argo-cd-and-helm-repository.md),
  [ADR-0009](ADR-0009-argo-cd-rights-for-la-suite.md), lsn-startx-context WP-0012 (the pointer WP) and WP-0003 (the suite budget)

## Context and problem

WP-0001 gave a single node (`sno`) on OpenShift. WP-0002 adds the compact cluster (3 schedulable control plane nodes)
and OKD, both on AWS IPI (user decisions of 2026-12-09 and 2026-12-10). The installer code for both exists and passes
its offline tests; nothing of either has run. This ADR fixes the choices that the code assumes, and says plainly what
is estimated or unknown, so that the first runs are read as tests of this ADR.

Every figure below is one of: **measured** (seen on a real run or read from a tool), **cited** (a document of this
workspace), or **estimate** (computed here, unverified).

## 1. The compact cluster

**The budget.** The suite on a single node, from lsn-startx-context WP-0003 (cited; itself an estimate "to be checked
against real usage"): about 16 vCPU of requests and 39 GiB, of which about 6 vCPU and 16 GiB are OpenShift itself.
So the suite and its operators ask for about **10 vCPU and 23 GiB**. The `check` floor (15 vCPU and 55 GiB allocatable
in all) is the allocatable capacity of a `m6i.4xlarge` with headroom, not a request total.

**Allocatable per node** (measured on the SNO of lsnsocle-t1: 16 vCPU, 64 GiB gave 15.5 vCPU and 60.7 GiB). For a
`m6i.2xlarge` (8 vCPU, 32 GiB) this scales to about 7.5 vCPU and 29 to 30 GiB (estimate).

| Option | Allocatable in all (estimate) | Platform requests (estimate) | Left for the suite | Verdict |
|---|---|---|---|---|
| 3 × `m6i.2xlarge` | 22.5 vCPU, about 88 GiB | 9 to 10 vCPU, 24 GiB: three etcd and three API servers, not one | about 12.5 vCPU against 10 asked: **tight on CPU**, memory is fine | **Default**, first run |
| 3 × `m6i.4xlarge` | 46 vCPU, about 180 GiB | same | ample | The fallback if the measure below says CPU requests pass 85% of the allocatable; twice the compute cost |
| 3 `m6i.xlarge` control plane + 3 `m6i.2xlarge` workers (`standard`) | 22.5 vCPU on the workers | 6 on the control plane | fits | More nodes, more cost; not needed for a lab |

Platform requests on a 3-node control plane are **not known**: the 9 to 10 vCPU is my estimate, the SNO figure of
about 6 is also an estimate. They are measured at the first run, by the user, read-only:
`oc describe nodes | grep -A8 'Allocated resources'`. If the CPU requests of the whole cluster pass 85% of the
allocatable once the `Suite` is `Available`, move to the `m6i.4xlarge` row. The 85% is a rule of thumb (accepted by
lsn-main as a technical rule, 2026-12-12), not a measured limit: it leaves room for the pods that restart together. This is the first test of this ADR.

**Per node.** WP-0003 gives requests per component, not per pod. The largest component is Messages (about 2.5 vCPU
and 5 GiB, spread over several pods) and the largest memory ask of one component is the file scanner (about 3 GiB).
Nothing there needs a node bigger than 8 vCPU; whether a `m6i.xlarge` (4 vCPU) would hold the pods that land on it is
not shown, and with the platform on every node I do not recommend it.

**Storage.** 150 GiB gp3 at 6000 IOPS per node for the root volume (the control plane puts etcd on it, as on the
SNO). The persistent volumes (about 110 GiB, WP-0003) come from the default `gp3-csi` StorageClass. EBS volumes live
in one availability zone and `gp3-csi` binds on first use: a database pod can only run on a node of its zone, so a
lost node of that zone means no failover for it. That is acceptable for a lab and written down so that nobody reads
the compact cluster as high availability for the data.

**Cost per hour** (estimate). The unit prices are those implied by the table of
[first-run B8](../user-guide/first-run-aws-ipi.md#b8-cost) (itself marked rough, to confirm with the AWS calculator);
I have no price list to cite.

| Item | Single node | Compact |
|---|---|---|
| EC2 | `m6i.4xlarge`, about $0.75 to 0.85 | 3 × `m6i.2xlarge`, about $1.15 to 1.30 (half the price of a `4xlarge` each) |
| NAT gateways (3), load balancers, public IPv4 | about $0.27 | about $0.27 (the installer builds the same network) |
| EBS | 250 GiB, 6000 IOPS: about $0.05 | 450 GiB, 3 × 6000 IOPS: about $0.11 |
| **Total** | **about $1.1 to 1.3** | **about $1.5 to 1.7** |

A three-hour run is about $5; 24 hours a day for a month is about $1,100 to 1,250 (730 hours). To check before the run
with the AWS Pricing Calculator for the region; the figures here are not a quote.

**Limits to read before the run** (read-only, run by the user; I do not know the answers):
- the on-demand vCPU quota of the account: the compact install needs 3 × 8 vCPU for the control plane plus the
  bootstrap machine (which I believe has the control plane type, so 8 more: not verified), so **32 vCPU at the peak (estimate)**, against 32 for the single
  node (16 + 16). `aws service-quotas get-service-quota --service-code ec2 --quota-code L-1216C47A` (the code of
  "Running On-Demand Standard instances", as I remember it: check the name in the answer);
- that `m6i.2xlarge` is offered in all three zones of the region: `aws ec2 describe-instance-type-offerings
  --location-type availability-zone --filters Name=instance-type,Values=m6i.2xlarge --region <region>`. If fewer than
  three zones offer it, the installer puts two control plane nodes in one zone.

**What changes in the roles** (done in the commits that go with this ADR, offline-tested):
- `check`: when the environment file gives the shape, the nodes expected are `control_plane_replicas` plus
  `compute_replicas`: fewer is a FAIL, more a WARN; a node that is cordoned or tainted `NoSchedule` does not count for
  the capacity, and no schedulable node at all is a FAIL (a compact cluster whose control plane did not become
  schedulable would otherwise pass the capacity check on nodes that carry no pod). `check-cluster` and `check` have the
  same node check.
- `openshift_install` records the installer's version line and release image next to `metadata.json`
  (`installer-version.txt`), for both distributions.
- Nothing else: the shape, the sizes and the NLB port 25 test already exist (WP-0002 T6).

**Not decided here:** ODF (decision of 2026-12-10: none for `v0.12`); MetalLB L2, which cannot work in a VPC (the NLB
test replaces it).

## 2. OKD

**The installer and the release image.** The role fetches `openshift-install` of the pinned version from the
`okd-project/okd` GitHub release (`4.22.0-okd-scos.9`, decision of 2026-12-10), checks `sha256sum.txt` against its
detached signature with the OKD release key shipped in the role (fingerprint checked), then the archive against that
list. This part is **tested offline against the real signed list of that release and a tampered copy**.

An installer carries the pointer to its release image: pinning the installer pins the release. On OpenShift 4.22.24,
`openshift-install version` prints `release image quay.io/openshift-release-dev/ocp-release@sha256:...` (measured in
the pinned execution environment). I expect the OKD installer to print its own, but **I have not run it**: the role
now records that line for every install, and the first OKD run shows it. `OPENSHIFT_INSTALL_RELEASE_IMAGE_OVERRIDE`
is never set by the role.

**Not known, to be read at the first OKD run (nothing can be checked from the repository):**
- *Boot images.* The installer takes the machine image from the stream data it embeds
  (`openshift-install coreos print-stream-json`). On OpenShift 4.22.24 that data holds an image for `eu-north-1`,
  `eu-west-1` and `eu-west-3` (measured, offline, no cloud call). Whether the OKD 4.22 SCOS stream has an AWS image in
  the region is **unknown**. `create cluster` stops on its own before creating anything if it has none, so the cost of
  finding out is nil; the same command can show it first once the installer is downloaded.
- *Pull secret.* The role writes the placeholder of the OKD documentation when no file is given; OKD pulls from public
  registries. Not tested on a run.

**Operators on OKD.** The Red Hat catalogs do not exist, so `redhat-operators` and `certified-operators` do not.

| Building block | On OpenShift (as run) | On OKD | Known |
|---|---|---|---|
| GitOps | `openshift-gitops-operator` (redhat-operators), instance `openshift-gitops` | a community Argo CD operator from `community-operators` | **Not known**: the package name, channel, install mode, the name of the instance, and above all the rights its controller gets (the default ClusterRole of ADR-0009 comes from the Red Hat operator; the community one gives a cluster-wide instance only to the namespaces named in its configuration). ADR-0009 is to be re-read for OKD |
| cert-manager | `cert-manager-operator` (redhat-operators) | community package | **Not known**: which catalog image and channel OKD 4.22 ships |
| CloudNativePG | `certified-operators` | `community-operators` | The switch exists in the role (`cnpg_source`); the package on that catalog is **not verified** |
| Keycloak | RHBK (`redhat-operators`) | the community Keycloak operator | Tested by lsn-operator on kind (community 26.6.4, CI e2e, cited from WP-0002), **not on OKD** |
| OpenSearch, lsn-operator | Helm and the STARTX CatalogSource | unchanged | the same charts |

I could not read the packages of the OKD catalog from here (the public listing is rendered by script and returned no
content). The first action of the OKD run is a read-only listing on the new cluster, **before any day 2 work**:
`oc get packagemanifest -n openshift-marketplace -o custom-columns=NAME:.metadata.name,CATALOG:.status.catalogSource,CHANNELS:.status.channels[*].name`.
Its output decides the OKD variants of the helm-repository charts, which helm-hachley writes (decision of
2026-12-10), and then the distribution-aware pass 1 of the role.

**What the role does until then.** `render` works on OKD. `apply` is refused on OKD with an explicit message, because
pass 1 would install a Subscription to a package that is not in the catalogs and wait 30 minutes for a CSV that never
comes. The refusal goes when the OKD variants exist (WP-0002 T3). `check` on OKD expects `community-operators` only,
and the version `4.22.z` matches `4.22.0-okd-scos.9` (tested).

### OKD day 2: what the first run read, and the variant of each building block

**Measured on the OKD single node (2026-12-12, user run, read by lsn-main).** Node CentOS Stream CoreOS 10.0.20260806-0,
kubelet and CRI-O 1.35.5. **One catalog only: `community-operators`**: no `redhat-operators`, `certified-operators` or
`redhat-marketplace` (the `check` rule that expects `community-operators` only is confirmed). Packages that matter:

| Package | Channels | Note |
|---|---|---|
| `argocd-operator` | `alpha` | the only Argo CD operator; no `openshift-gitops-operator` |
| `cert-manager` | `candidate`, `stable` | |
| `keycloak-operator` | `alpha`, `candidate`, `fast` | |
| `cloudnative-pg` | none | **absent**; PostgreSQL operators there are `percona-postgresql-operator` and `stackgres` only |
| an OpenSearch operator | none | only `ack-opensearchservice-controller` (AWS managed service): irrelevant, see below |

The install took 39 minutes (11:22 to 12:01 UTC), `check-cluster` was all PASS, and the
allocatable capacity of an `m6i.4xlarge` is 15.5 vCPU and 60.7 GiB.

**One variant per building block**, from the charts of helm-repository 21.3.471 (read-only) and the OKD packages above.
What is a fact is marked *read*; what rests on knowledge of the operators and was **not checked on OKD** is marked *to
check*, with the free action that settles it.

| Building block | On OpenShift (as run) | On OKD | What changes in the charts |
|---|---|---|---|
| OpenSearch | `cluster-opensearch`: the upstream operator is a **Helm subchart** (`opensearch-operator` 3.0.14, packed in the signed chart), not OLM. SCC and Tuned objects | **unchanged** | nothing, *read*: no OLM package is involved. SCC and the Node Tuning Operator exist on OKD (to check at the run: the `Tuned` and the SCC apply) |
| lsn-operator | STARTX CatalogSource (`cluster-lasuite`), OLM | unchanged | nothing: OLM exists on OKD |
| cert-manager | `openshift-cert-manager-operator`, channel `stable-v1`, `redhat-operators`, namespace `rhcertmanager-operator` | package `cert-manager`, channel `stable` (`candidate` is not for a lab we want to repeat), `community-operators` | in the child `lasuite-certmanager-operator`: `subscription.operator.name`, `.source.name`, `.channel`, `.csv`, and `subscription.version` (the startingCSV). The CRDs are the same `cert-manager.io/v1`. *To check*: the package installs in which mode (OwnNamespace or AllNamespaces), the namespace it expects, the CSV version of `stable` |
| CloudNativePG | `cloudnative-pg` from `certified-operators`, channel `stable-v1` | **no OLM package.** Install the operator as a Helm chart through Argo CD | see "CloudNativePG" below |
| Keycloak | `rhbk-operator` from `redhat-operators`, channel `stable-v26.6`: **startingCSV `rhbk-operator.v26.6.10-opr.1` at least** (user decision of 2026-12-21: 26.6.10 is a Critical update, RHSA-2026:115627 and RHSA-2026:115628, CVE-2026-127227, an account takeover through a brokered login). The chart `cluster-argocd` up to 21.3.502 still starts it at `v26.6.9-opr.2`, with Automatic approval; the pin moves in the helm-repository first, then the default chart of the role. From 2026-12-28 the default root of the role, chart `suite` 21.3.509, starts it at `v26.6.10-opr.1` (child `lasuite-rhbk-operator`, `cluster-rhbk` 21.3.418, channel `stable-v26.6`, Automatic approval; helm-repository master 931381f257); whether the channel offers that CSV is checked on the cluster before the sync (docs/environment-file.md, "Moving a root to chart suite"). The root operators of `cluster-argocd` stay on Automatic approval in v0.11 (user decision of 2026-12-21); an ADR decides again in v0.12, between Manual approval and an alert on a change of the CSV permissions. From `v26.6.9-opr.2` to `v26.6.10-opr.1` the CSV keeps the same cluster permissions, permissions, owned CRDs and webhooks; only `relatedImages` changed (CSV extracts on the lab, 2026-12-21) | package `keycloak-operator`, channel `fast` or `candidate`, `community-operators` | in the child `lasuite-rhbk-operator`: name, source, channel, startingCSV. The `Keycloak` and `KeycloakRealmImport` CRs are `k8s.keycloak.org` in both, and `cluster-rhbk` sets no image in the CR, so the community operator uses its own (`quay.io/keycloak/keycloak`, public). The dev PostgreSQL image of the chart (`registry.redhat.io/rhel9/postgresql-16`) is never used: the root sets `database.enabled: false`. *To check*: the CSV version of the channel against lsn-operator's 26.6.4 tests, and that its CRD versions match the chart |
| GitOps | `openshift-gitops-operator` 1.22.6, channel `gitops-1.22`, instance `openshift-gitops` created by the operator | package `argocd-operator`, channel `alpha`, `community-operators` | the most delicate one, below |

Images from `registry.redhat.io` cannot be pulled on OKD (no Red Hat pull secret): in the six charts at 21.3.471 the
only one is the dev PostgreSQL of `cluster-rhbk`, disabled by the root (and one keepalived example, not used).

**CloudNativePG.** The operator must come from a chart or a manifest, and the `cluster-cloudnativedb` chart already
holds only the `Cluster`, the loader and the S3 objects once its `operator.enabled` is false. Two ways:

- *A. helm-hachley wraps the upstream chart as a dependency of `cluster-cloudnativedb`* (alias `operator`, as
  `cluster-opensearch` does with the OpenSearch operator, whose archive sits inside the signed chart): the upstream
  chart is packed under the Startx signature. **Recommended.** `verify_charts.py` keeps its single key, and no
  Argo CD source outside the helm-repository appears.
- *B. An Argo CD Application straight on the upstream chart repository.* It adds a source that the Startx key does not sign, so
  the single-key rule of ADR-0009 (R2) would have to open to a second key or to an exception: refused unless A is not possible.

The operator version follows the chart `appVersion` (CNPG 1.30.x as the OpenShift path runs it); the upstream chart
version that carries it is to be pinned by helm-hachley, not by me (*to check* at the chart's release).

**Argo CD: an OKD profile.**
1. *Pass 1 (the role).* The Subscription changes package (`argocd-operator`), channel (`alpha`), source
   (`community-operators`) and startingCSV, in a namespace the operator group supports. The role already holds these as
   `gitops_operator_package`, `_namespace`, `_channel`, `_version`; they need a **distribution default** (OKD values) and a
   `gitops_operator_source`, not a new mechanism. The ConsolePlugin (`gitops-plugin`) is OpenShift GitOps only and is left
   out of the OKD values, and `GitopsService` leaves the `providedAPIs` of the operator group.
2. *The instance.* The community operator creates **no** default instance: the chart already creates the `ArgoCD`
   object in pass 2 (`argocd.enabled`), in `openshift-gitops`; *to check*: that the `alpha` CSV serves `argoproj.io/v1beta1`
   (the chart writes `v1beta1`; `v1alpha1` was the older version of the CRD).
3. *The rights, which is the part of ADR-0009 to redo.* ADR-0009 assumes the default ClusterRole that OpenShift GitOps gives the
   application controller (reads everything) and the `argocd.argoproj.io/managed-by` namespaces (Roles for the controller there). The
   community operator **scopes an instance to its own namespace unless the operator is told which namespaces may hold a
   cluster-scoped instance** (the `ARGOCD_CLUSTER_CONFIG_NAMESPACES` setting of the operator, set on the Subscription
   `config.env`). Without it the controller gets no ClusterRole, and the CRDs, SCC, webhooks and Tuned of the stack
   (the cluster-scoped writes of `argocd-rights`) cannot be applied. The `managed-by` label works the same
   (it is an argocd-operator feature). With that setting the ClusterRole the community operator creates is **not known
   to me**: it may read everything or hold wider verbs. So the order is: set the cluster-config namespace, then read the
   ClusterRole the operator creates (same read as the R3 read of the OpenShift path), then decide whether
   `argocd-rights` is enough, as ADR-0009 did for OpenShift. Until that read, ADR-0009 does not extend to OKD.
4. *Where the variants live.* **A second values file in the same chart versions**, not a second chart and not a
   `distribution` switch inside the shipped values: `values-lasuite-gitops-okd.yaml` (pass 1 and 2) and
   `values-aoa-lasuite-okd.yaml` (the root), in `cluster-argocd`, selected by the role from `gitops_distribution`
   (`gitops_argocd_values_file` and `gitops_root_value_files` are already settings, and `verify_charts.py` already renders the root with
   its `valueFiles`). One chart version, one signature, one provenance check; the OKD root differs from the OpenShift one only in the four
   operator children above. The pins stay exact (no range, ADR-0007).

**Three rules for the OKD path** (lsn-security review of the section above, 2026-12-12):

1. *Packing an upstream chart is not signing its content.* Under option A the Startx signature would vouch for a chart
   STARTX did not write. helm-hachley must verify the upstream archive **before** packing it: the upstream signature or
   provenance if the project publishes one, else a SHA-256 taken from the upstream release and recorded in the chart. The
   `opensearch-operator` subchart of `cluster-opensearch` is in the same case and gets the same check (to ask helm-hachley
   and helm-security; I have not looked at how it was packed).
2. *Community operators: Manual approval, pinned startingCSV.* On OKD the most privileged component, `argocd-operator`
   (cluster-scoped once the cluster-config namespace is set, so close to cluster-admin), comes from `community-operators` on
   `alpha`. With `Automatic` approval it would upgrade itself to whatever the community publishes. For `argocd-operator`,
   `cert-manager` and `keycloak-operator` on OKD: `startingCSV` pinned and `installPlanApproval: Manual`, so that an upgrade
   is a reviewed step; `cert-manager` on `stable`, and the Keycloak channel that moves least (read at the run). OpenShift
   keeps `Automatic` for GitOps (a Red Hat-signed catalog); that does not carry over. Consequence for the role: the first
   InstallPlan also waits for approval, so pass 1 on OKD needs a task that approves **only** the InstallPlan whose
   `clusterServiceVersionNames` is the pinned CSV, and refuses any other plan with its name in the message (the plan of an
   upgrade stays unapproved). That task and its offline test come with T3, with these conditions (lsn-security), each refusal tested offline:
   - `spec.clusterServiceVersionNames` of the plan is **exactly** the expected set: the pinned CSV, or the pinned CSVs when
     several Subscriptions share the namespace. A plan that drags in an extra CSV (an OLM dependency) is refused and named;
   - it is the first install: no CSV of that package already in the namespace, else it is an upgrade and stays the user's;
   - the plan belongs to our Subscription in the expected namespace and comes from the expected CatalogSource
     (`community-operators` in `openshift-marketplace`);
   - better: `status.bundleLookups[].path`, the bundle image, pinned **by digest** next to the startingCSV, so the bundle behind
     the CSV name is the one that was read (the three digests are in the table above, read on 2026-12-12);
   - the approval is a patch with a `resourceVersion` precondition: it approves the plan that was checked, not whatever
     is there by then.
3. *Images by digest or by tag.* The community CSVs may reference their images by tag. The `relatedImages` and the
   `spec.install` deployments of the three CSVs are **to read** at the next OKD cluster, with the packagemanifest read; if
   they use tags, that is a **known gap of the OKD path**: the image under a tag can change with no change on our side. It
   is recorded here, not fixed (no image mirroring is planned).

**What the role does, once the variants exist (T3, lsn-socle, 1 day).** `gitops_distribution` selects the values file and
the operator defaults, the refusal of `apply` on OKD goes, `check` already knows OKD, and the test of the chart
(`make test-gitops-chart`) renders the OKD root as it does the OpenShift one (strict coverage of every written kind,
the same three `managed-by` namespaces). Nothing of this is written before helm-hachley publishes the OKD files: the role
cannot choose values that do not exist in a pinned chart.

**Measured on the OKD run, second read (2026-12-12, UTC afternoon, `packagemanifest` of the three packages, by the user).**
The catalog image is `registry.access.redhat.com/redhat/community-operator-index:v4.22`: **a tag that moves**, so a pinned
startingCSV works only while that CSV stays in the catalog (a gap to record; a CatalogSource of our own pinned by digest is
an idea, not a decision).

| Package, channel | CSV | Install modes | CRDs it owns (the ones that matter) | Images listed (`relatedImages`) |
|---|---|---|---|---|
| `argocd-operator`, `alpha` (only) | `argocd-operator.v0.19.0` | **AllNamespaces only** | `argocds.argoproj.io` **v1beta1** and v1alpha1, `applications`, `applicationsets`, `appprojects`, `namespacemanagements`, `imageupdaters`, `notificationsconfigurations` | operator `quay.io/argoprojlabs/argocd-operator:v0.19.0` (tag); bundle `quay.io/community-operator-pipeline-prod/argocd-operator@sha256:13436baefebb51ffaec0d7d09c6f78a0c08f74ae2b09bcdaee1c96cd24b684ce` |
| `cert-manager`, `stable` and `candidate` (same CSV) | `cert-manager.v1.16.5` | **AllNamespaces only** | `cert-manager.io/v1` (certificates, issuers, clusterissuers, certificaterequests) and `acme.cert-manager.io/v1` | `quay.io/jetstack/cert-manager-{controller,webhook,cainjector}:v1.16.5` (tags); bundle `quay.io/community-operator-pipeline-prod/cert-manager@sha256:d8037cd7653b257737cec92308042cf71d559c6c2886d07b1879b5e432eeebcd` |
| `keycloak-operator`, `alpha` | `v19.0.3` | Own, Single | `keycloaks.keycloak.org/v1alpha1` (the legacy API): **unusable** | tag |
| `keycloak-operator`, `candidate` | `v20.0.0-alpha.7` | Own, Single | `k8s.keycloak.org/v2alpha1` | tag; an alpha |
| `keycloak-operator`, `fast` (default) | `keycloak-operator.v26.8.2` | Own, Single, **All** | `keycloaks` and `keycloakrealmimports` `k8s.keycloak.org` **v2alpha1 and v2beta1**, plus `keycloakoidcclients`, `keycloaksamlclients` | `quay.io/keycloak/keycloak-operator:26.8.2` (tag); bundle `quay.io/community-operator-pipeline-prod/keycloak-operator@sha256:2990fd7065dba9777d5c04e9590fcfce9e564d8161bc54431fddbbc5fe3af93c` |

What this settles, and what it changes in the analysis above:
- **Argo CD:** `argoproj.io/v1beta1` is served, so the `ArgoCD` object of the chart is valid (the point "to check" is closed).
  The operator installs in **AllNamespaces mode only**, so pass 1 on OKD needs an OperatorGroup that targets all namespaces
  (`target: all-ns`, as the role already writes), in a namespace without another OperatorGroup. The ClusterRole question stays open.
- **cert-manager:** the only version is **1.16.5**, three to five minors behind what OpenShift runs (1.19 and 1.21 in the charts).
  Same API (`cert-manager.io/v1`), so the charts keep working, but it is past what upstream still maintains; **whether the
  OKD path accepts it is for lsn-security** (a cert-manager of our own through Helm would be the alternative, with the signed-packing rule 1).
  `stable` and `candidate` are the same CSV: pin `stable`.
- **Keycloak:** `fast` is the **only usable channel** (`alpha` is the legacy API, `candidate` an alpha). "The channel that
  moves least" does not exist: the control is the pinned CSV plus Manual approval (rule 2). **26.8.2 is a minor ahead
  of the RHBK 26.6.9 of the charts and of the 26.6.4 that lsn-operator tests**: the OKD run of the chain is the first
  test on that version. The chart writes `v2alpha1`, which `fast` still serves. The OKD path stays on its pin under
  Manual approval, so its pinned CSV must be a release that fixes CVE-2026-127227 (the RHBK side moves to
  26.6.10, user decision of 2026-12-21). **The first community release with the fix is Keycloak 26.8.3** (the
  Keycloak 26.8.3 release notes and blog post on keycloak.org, 2026-12-15, issue #56244; the fix is commit
  `af9472e700d3d63fef7aa6cbebf183c7a19e2890`, in 26.8.3 and 26.8.4, not in 26.8.2). No community 26.6 or 26.7
  release has it, so the OKD minimum is a minor ahead of the RHBK 26.6 line, not a patch. The OKD pin to test is
  **26.8.4**, by digest (lsn-security, 2026-12-21: 16 more CVEs fixed, and #56328 on the flows after a broker login).
  **Condition:** the community operator and the `Keycloak` CR are tested on 26.8 before it becomes the OKD pin;
  the 26.8.2 of the trial does not count.
- **Images (rule 3):** the operators and their operands are **referenced by tag** in `relatedImages`; only the bundle itself is a
  digest. Recorded as a **known gap of the OKD path**. The three bundle digests above are the values for the digest pin
  of rule 2 (`status.bundleLookups[].path`), to be confirmed against the InstallPlan at the install.

### The OKD trial of 2026-12-12 (all times UTC)

The first OKD run, by the user, on a throwaway single node (`lsnsocle-okd`), then a time-boxed trial of the day 2 chain by hand, one
phase at a time, in a script outside the repository that lsn-security reviewed (sha256 `bb394071...1cb2`, 437 lines). **This
settles the table of "Operators on OKD" above; where they differ, this section wins.** Nothing was applied through the `gitops`
role: the trial did not test Argo CD syncing a chart, which is T3.

**The run.** Installer `4.22.0-okd-scos.9` (signature checked), release image
`quay.io/okd/scos-release@sha256:ec8d6dc47890317f33f435200bd7b2de7746c84f2c3d3c39d38510fd9aec6833`, installed 11:22 to 12:01 (39 minutes),
`check-cluster` all PASS, allocatable 15.5 vCPU and 60.7 GiB on an `m6i.4xlarge`. The cluster lived from 11:22 to about 13:27 (a bit over
two hours; about $2.3 to 2.7, estimate at $1.1 to 1.3 an hour). The destroy ran from 13:20.

**What passed**, each operator through OLM with a Subscription `Manual`, a pinned `startingCSV`, and an InstallPlan that the script approved
only after the five conditions of lsn-security (the exact CSV set, a first install, our Subscription and catalog, the bundle digest,
and a `resourceVersion` guard). No plan was refused and `bundleLookups` was never empty:

| Step | Result |
|---|---|
| CloudNativePG `v1.30.2`, `cloudnative-pg` `stable-v1`, from the OperatorHub.io catalog pinned by digest, in `cnpg-system` | Succeeded; operator image by digest; pod label `app.kubernetes.io/name=cloudnative-pg` as lsn-operator's NetworkPolicy needs |
| Keycloak operator `26.8.2` (`fast`, community), OperatorGroup on the platform namespace | Succeeded; serves `keycloaks.k8s.keycloak.org` `v2beta1` and `v2alpha1` |
| lsn-operator `v0.10.0-rc.2`, catalog pinned by digest | Succeeded; the six CRDs; all controllers up |
| SuitePlatform (Keycloak and its CNPG database, PostgreSQL, Valkey) | `Available`; `IdentityReady=True` ("the lsn-operator client works") with Keycloak `26.8.2` under the `restricted-v2` SCC; Route created; no pull secret anywhere |
| Suite with no app | `Available`; **no realm**: a Suite creates its realm only when an app that signs in is enabled (lsn-operator, corrected after the first reading) |
| Suite with Docs enabled and a dummy S3 | `IdentityReady=True` ("realm okd and its clients are reconciled"), secret `okd-docs-oidc` written, the Suite's CNPG cluster and both Valkey StatefulSets up. Red only for the dummy S3, as designed. This is the real test of the community Keycloak `26.8.2` against what lsn-operator tested (`26.6.4`, Red Hat `26.6.9`) |
| The `ProviderAvailable=False` of the platform for `objectStorage` and `opensearch` | Expected, not an OKD difference: the platform checks every kind with its defaults (a v0.11 item of lsn-operator) |

**Not covered:** the apps themselves, backups, an upgrade, lsn-operator rc.3, Argo CD syncing from a chart, a cert-manager, OpenSearch.

**Argo CD on OKD (the answer to ADR-0009).** With the community `argocd-operator` `v0.19.0` and `ARGOCD_CLUSTER_CONFIG_NAMESPACES`
set to the instance namespace, the controller gets a ClusterRole `* | * | *` plus `serviceaccounts | impersonate`: cluster-admin
(`can-i '*' '*'` is `yes`), which `argocd-rights` could not narrow. With **`spec.defaultClusterScopedRoleDisabled: true`** on the
`ArgoCD` (the field exists in `v1beta1`), the operator removed that ClusterRole and its binding by itself: `can-i '*' '*'` answers `no`,
the cluster-scope list has no `*.*` and no `impersonate` on ServiceAccounts, an unlabelled namespace gets nothing, and a namespace
labelled `argocd.argoproj.io/managed-by` gets a full namespaced Role (with `serviceaccounts` impersonation inside that namespace).
**The OKD profile of ADR-0009 is therefore:** a cluster-scoped instance with `defaultClusterScopedRoleDisabled: true`, **required (the
`gitops` role refuses an `ArgoCD` on OKD without it, with an offline test)**, plus one ClusterRole of ours that mirrors the OpenShift GitOps
default (read everything, `*` on RBAC as ADR-0009 states) and the writes of `argocd-rights`, under the same coverage test.
Because the managed-by Role carries impersonation of the ServiceAccounts of its namespace, a namespace whose ServiceAccounts hold
a ClusterRoleBinding (the OpenSearch operator's) extends what Argo CD can do through it: **label only the namespaces that Argo CD must
manage.** Open for T3: prove that the instance still syncs a cluster-scoped object (a CRD and a ClusterRole of a test chart) with our
ClusterRole bound, reading only the `clusterResources` key of the in-cluster Secret or the ArgoCD status, never the whole Secret; and read, at the
next OpenShift run (`r3-read`), whether the OpenShift GitOps managed-by Role also carries impersonate, so that both profiles are written the same way.

**Decisions taken in the trial (lsn-main, lsn-security, 2026-12-12), to carry into T3:**
- *CloudNativePG on OKD* comes from the OperatorHub.io catalog **pinned by digest**, in a CatalogSource **in the namespace of the CNPG
  Subscription** (never `openshift-marketplace`: a global catalog lets any namespace install anything from OperatorHub), with no registry
  polling and a `restricted` pod; the same package and channel as OpenShift (`cnpgSource` already switches it). It is an **unsigned
  third-party catalog**: a new digest is a new review (`opm render`, a diff of the `cloudnative-pg` package, by lsn-security). Digest read
  2026-12-12: `quay.io/operatorhubio/catalog@sha256:e6c927e2...88b6` (an image index; the running pod shows its amd64 manifest `5428ecbd...`).
  Proposed as the supported path (lsn-main confirms). The packing of the upstream CNPG chart into `cluster-cloudnativedb` is on hold at
  helm-repository, and rule 1 above lives in its ADR-0011 and WP-0006.
- *cert-manager on OKD*: the community catalog has only `1.16.5`, past what upstream maintains; for the supported path, the upstream Helm
  chart at the OpenShift version (`1.21`), packed under the signed-packing rule by helm-hachley. `1.16.5` was accepted for this trial only.
- *OpenSearch* keeps its signed Helm subchart (the OperatorHub.io operator is `2.8.0`, by tag); it was not part of the trial.
- The three community operators (`argocd-operator`, `cert-manager`, `keycloak-operator`) are `Manual`, pinned by `startingCSV` and bundle
  digest, with the approval conditions above; lsn-main chose that the role approves exactly the pinned first plan, so the install stays
  unattended and an upgrade stays with the user.

**Images.** The workloads that run were recorded by `imageID` (files `images-*.tsv` of the run). By digest in their CSV or by the operator:
CloudNativePG operator and PostgreSQL (`ghcr.io`), Valkey (`docker.io`, no 429), Argo CD `quay.io/argoproj/argocd@sha256:2fb3efa9...a09` and Redis
(`public.ecr.aws`), by the operator. **By tag**, a known gap of the OKD path (the image under a tag can change with no change on our side):
the Keycloak operator `quay.io/keycloak/keycloak-operator:26.8.2` (ran as `sha256:7ba23aab...79c1`), the Keycloak server
`quay.io/keycloak/keycloak:26.8.2` (ran as `sha256:410dba71...faa51`), the Argo CD operator `quay.io/argoprojlabs/argocd-operator:v0.19.0`
(ran as `sha256:28440a09...211ec`) and the cert-manager images `v1.16.5` (not run). The `community-operators` catalog itself is
`registry.access.redhat.com/redhat/community-operator-index:v4.22`, a tag that moves: a pinned `startingCSV` works only while it stays in
that catalog.

**The teardown, and a defect it found.** `destroy-cluster` passed (13:20, the metadata copy of the first-run fix worked). The
`teardown-check` then failed three times (the last at 13:43) on 10 to 13 EC2 resources that the tagging index kept listing: an instance,
three NAT gateways, volumes, interfaces, an endpoint and a snapshot. EC2 itself said they were gone: the instance `terminated`, the NAT gateways
`deleted`, and `NotFound` or an empty answer for the endpoint, the snapshot, the interfaces and the volumes, with **no AMI and no snapshot
owned by the account for the cluster** (checked by tag and by name). The check tolerated only the `vpc-endpoint` type (first run), so
every other type failed on the lag. Fixed in `a3e74cd`: each EC2 type is asked with its own describe call and a terminated or deleted
resource counts as gone, a type outside the map is still a leftover, and AMIs and snapshots owned by the account are checked directly. The
fix reached the user's runs with the pin of 2026-12-12 (`dcff8d8`).

**Decision of the user, 2026-12-13 (through lsn-main): the `teardown-check` of `lsnsocle-okd` is not run again.** The user accepts the
read-only EC2 reads of 2026-12-12 as the proof that no EC2 resource of the cluster is left: no instance (the one of the cluster `terminated`), no NAT gateway
(`deleted`), no volume, interface, endpoint or snapshot, and no AMI or snapshot owned by the account for the cluster (checked by tag
and by name). What this proof does not cover, said plainly: it covers the EC2 types only. The report of the failed check lists the leftovers capped at
10 names per line, so 3 of the 23 names of the installer-tag line were never shown, and no non-EC2 resource of the installer (a load
balancer of the API, for example) was read: the tagging index can lag on those as well. It closes with one read-only
`resourcegroupstaggingapi get-resources` per tag (`kubernetes.io/cluster/<infra id>` and `lsn-socle`) more than a day after the destroy:
an empty answer, or only EC2 ids that EC2 already reported gone. The fixed role never ran on a real cluster, so the corrected query shapes
rest on the offline tests and on the samples (hand-written, to be replaced by recorded ones), not on a PASS of the check itself. The
first PASS of the fixed role will come with the compact cluster run. The local `cleanup` phase of the script needs a PASS of the
check: for this cluster the secret part of the leftovers (the `auth` directories of `installer.destroyed-*`) is removed by hand
after an `ls`, and the logs, `metadata.json` and `installer-version.txt` stay as evidence.

**The tagging reads of 2026-12-13 (read by the user, relayed by lsn-main).** The user ran the four read-only
`resourcegroupstaggingapi get-resources` calls, one per tag, `kubernetes.io/cluster/<infraID>` and `lsn-socle=lsnsocle-okd`, in `eu-north-1`
(the region of the cluster) and in `us-east-1`. All four answers are empty: no ARN under any header. The reads came about 22 hours after
the destroy of 2026-12-12 (13:20, local time of the logs), not the "more than a day" planned above. The delay matters little here: the
tagging index lags on recent tag changes, and everything the installer created had carried its tags for hours before the destroy, so
it was indexed; a lag after a delete shows a resource that is already gone, it is not a reason for an empty answer.
What this proves, and what it does not: **nothing carrying the two tags is left in these two regions, as the tagging API sees it.** Not
covered by this read: the Route 53 records (they cannot be tagged, so the records `api` and `*.apps` of the cluster in the public zone
are not shown by any tagging read), the IAM roles and instance profiles of the installer (not read directly, and not claimed to be listed by
the tagging API), and any resource without these two tags (the installer tags what it creates, and no untagged resource is known). The
Route 53 and IAM parts close with direct read-only reads (`route53 list-resource-record-sets` filtered on the cluster name,
`iam list-roles` and `iam list-instance-profiles` filtered on the infraID prefix), to be run by the user after the compact run; an empty
answer widens the claim in a later commit. The remaining points of the paragraph above are unchanged: the fixed `teardown_check` role
has not had a PASS on a real cluster yet (the compact run will give the first one), and the `auth` directories of
`installer.destroyed-*` are removed by the user by hand after an `ls`.

### The compact run of 2026-12-13 (`lsnsocle-c3`, all times UTC)

Report: [2026-12-13-compact-run-c3.md](../reports/2026-12-13-compact-run-c3.md). 3 × `m6i.2xlarge`, 150 GiB gp3, OpenShift 4.22.24, eu-north-1.

**The measure.** Allocatable 22.5 vCPU and 89.1 GiB in all (7.5 vCPU and 29.7 GiB per node). With the platform and the Suite that
GitOps deploys (Docs, Drive and Messages, Available), the requests are **10.64 vCPU = 47.3%** (per node 46.1 to 48.6%) and **36.0 GiB =
40.4%** (per node 39.2 to 41.3%), on 240 pods. That is 37.7 points under the 85% rule. Messages was Available without SES or MX. The
6 volumes of the Suites were spread over the 3 zones. The 4 pods in error were retries of the `kube-controller-manager` installer.

What the figure does not cover: the lab Suite `allinone` (1 replica) was applied 7 seconds before the second reading and was not
measured. The wait of the helper matched `ProviderAvailable=True` as `Available=True` and left at the second poll (fixed). Both
readings (240 and 243 pods) describe the same state, the GitOps Suite. The lab `allinone` could not have added its apps in any case:
it refuses to adopt the apps that `suite` owns (the live no-adoption proof, in the report). The full `allinone` measure goes on the
next run.

**The decision.** `m6i.2xlarge` is confirmed as the default of the compact shape and the `m6i.4xlarge` fallback is not needed on this
measure: the rule was "move to `m6i.4xlarge` if the CPU requests pass 85% once the Suite is Available", and they are at 47.3%. The
headroom (11.9 vCPU, 53 GiB) is for the pods that restart together and for the lab `allinone`; if that Suite on its own pushes the
total over 85% on the next run, this paragraph is reopened. The status stays `proposed`: the acceptance is the user's, after the
runs listed in Decision.

**The first PASS of the fixed `teardown_check` role.** After the destroy (22 resources, applied by checksum) the check gave 6 of 6
PASS at 20:36: nothing tagged for the cluster (5 EC2 entries still listed by the tagging index, which lags, and EC2 reports all 5
gone), no AMI and no snapshot owned by the account, no record of the cluster in the zone, the environment zone and its delegation in
the parent zone intact (22 resources were planned to destroy; the apply log has no summary line). The check does not see an untagged resource or one that exists in IAM only. This replaces "the fixed role never ran on a real cluster": the corrected query shapes now rest on a
real PASS, not only on the offline tests. The local secrets were removed by `cleanup`.

**The OKD proof is closed.** The read-only reads of 2026-12-13 20:30 for `lsnsocle-okd` (Route 53 records of the cluster in the
public zone, IAM roles and IAM instance profiles of the installer) were all empty. With the EC2 reads of 2026-12-12 and the four empty
tagging reads of 2026-12-13, nothing of that cluster is left that these reads can see. What stays out of the claim: a resource
without the two tags and not in Route 53 or IAM, and no read of load balancers by name; none is known.

## Decision

Chosen: the compact cluster defaults to 3 × `m6i.2xlarge` with the measure above deciding the `m6i.4xlarge` fallback;
OKD installs from the signed OKD release with the pinned version, its release image recorded; day 2 on OKD waits for the
catalog listing and the OKD chart variants and is refused until then. Both are first runs by the user, after the
re-test of the fixes of 2026-12-11 on OpenShift, in this order:

1. OKD single node: install, `check-cluster`, the catalog listing, teardown (about 3 hours). It needs no day 2.
2. Compact on OpenShift: install, `check-cluster`, day 2 (the OpenShift path of ADR-0007 and ADR-0009), `check`, the
   allocated-resources measure, the port 25 NLB test, teardown.

## Consequences

- Good: each unknown has a named first action that costs nothing or reads only; the first runs can fail without
  surprise on cost or on a late wait.
- Bad: the OKD day 2, the part that matters for the `v0.12` gate, is not designed beyond its inputs; it depends on
  helm-hachley and on the listing.
- Follow-up: record the measured figures here (allocated requests, the release image of OKD, the catalog packages) at
  the runs, turn the estimates into measures, then accept this ADR.
  Done on 2026-12-13 for the compact allocated requests (above); still to record: the full lab `allinone` measure on the next compact run.
- Acceptance (2026-12-19, the user, asked by lsn-main): the sizing `3 × m6i.2xlarge` (47.3 % of the CPU requested and 40.4 % of the memory, measured on the
  platform and the GitOps Suite on 2026-12-13) is accepted. **Open point, kept:** the lab Suite `allinone` was not in that measure; it is taken on the next compact run,
  and the fallback to `m6i.4xlarge` still applies if the CPU requests pass 85 %. Nothing else of this ADR is closed: the OKD day 2 stays refused until the catalog
  listing and the OKD chart variants exist.
