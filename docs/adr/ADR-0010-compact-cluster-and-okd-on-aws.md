# ADR-0010: The compact cluster and OKD on AWS: sizing, sourcing, and what is not known yet

- Status: proposed
- Date: 2026-12-12
- Deciders: lsn-socle (design for lsn-main, who reviews); the user (acceptance after the first real runs)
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
