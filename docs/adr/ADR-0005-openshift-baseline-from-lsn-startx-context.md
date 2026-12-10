# ADR-0005: The OpenShift baseline moves here from lsn-startx-context

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (coordination with lsn-main, 2026-12-10)
- Related: lsn-startx-context [ADR-0024](https://github.com/startxfr/lsn-startx-context/blob/main/docs/adr/ADR-0024-lsn-socle.md),
  [WP-0003](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0003-openshift-platform-baseline.md),
  [WP-0012](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0012-openshift-baseline-compact-okd.md),
  [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md), [WP-0002](../wp/WP-0002-okd-sno-and-compact-cluster.md)

## Context and problem

The OpenShift baseline that the suite needs was built by hand on the lab single node and is
kept as drafts, scripts and runbooks in lsn-startx-context `environments/openshift/`
(WP-0003, done) and planned for the compact cluster and OKD (WP-0012). ADR-0024 gives this work
a long-term home here, step by step.

## Considered options

1. Move the whole directory at once.
2. Move each building block when its role here is written and tested, and keep in
   lsn-startx-context what belongs to the lab and the operator gates.

## Decision

Chosen option 2.

- **What moves, in this order** (amended by [ADR-0007](ADR-0007-day-2-through-argo-cd-and-helm-repository.md):
  moves 1 to 3 go to charts of the STARTX helm-repository, written by its own session, installed
  through Argo CD; there is no `prerequisites` role):
  1. `subscriptions/` (cert-manager, CloudNativePG, RHBK; MetalLB and External Secrets optional)
     → helm-repository charts `cluster-certmanager`, `cluster-cloudnativedb`, `cluster-rhbk`;
  2. `opensearch/` (operator values, SCC of lsn-startx-context ADR-0020, RBAC, Tuned profile)
     → helm-repository chart `cluster-opensearch`;
  3. `tests/uwm-scrape.yaml` and user workload monitoring → a helm-repository chart (to agree);
  4. `scripts/preflight.sh` → role `check`;
  5. `s3/` (suite buckets, IAM, CORS, backup bucket) → an OpenTofu module (done: `suite_s3`, WP-0001 T4).
- **What stays** in lsn-startx-context: the lab environments and operator gates
  (`lasuite-dev/`, `demo/`, the gate notes, the retired test beds), run by lsn-assist.
- **How a block moves:** the role is written and tested here; then the coordinating session
  lsn-main validates the change on the lsn-startx-context side (a pointer in its README, the
  old files removed or marked as moved). Nothing is removed there before the role works.
- **WP-0012 of lsn-startx-context** (compact cluster, OKD, MetalLB L2) is taken over by this
  repository as [WP-0002](../wp/WP-0002-okd-sno-and-compact-cluster.md); WP-0012 becomes a
  pointer, by a change proposed to lsn-main.

## Consequences

- Good: one owner for the cluster and its prerequisites; the lab keeps working during the move.
- Bad: for a while the baseline exists in both places; each README says which copy is current.
- Follow-up: moves 1 to 4 are WP-0001 tasks, move 5 follows the suite S3 task of WP-0001.
