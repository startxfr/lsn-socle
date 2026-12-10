# WP-0002: OKD single node on AWS and the compact 3-node cluster

- Status: draft (target 2027-02-19, two weeks before the lsn-operator `v0.12` gate of 2027-03-05)
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-10
- Related: [WP-0001](WP-0001-aws-ipi-sno-and-prerequisites.md), [ADR-0005](../adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md),
  lsn-startx-context [WP-0012](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0012-openshift-baseline-compact-okd.md)
  (taken over by this WP), [WP-0010](https://github.com/startxfr/lsn-startx-context/blob/main/docs/wp/WP-0010-release-roadmap.md)

## Objective

The `v0.12` gate of lsn-operator, and later the bench gate of `v1.0.0-rc.1`, have an OKD 4.22
single node on AWS and a compact 3-node OpenShift 4.22 cluster, both built from this
collection with the suite prerequisites.

## Scope

- In (from lsn-startx-context WP-0012):
  - OKD 4.22 single node on AWS, with the community equivalents of the Red Hat building blocks
    (at least Keycloak and cert-manager tested);
  - a compact 3-node OpenShift 4.22 cluster with the prerequisites, set up in January 2027;
  - MetalLB L2 with an `IPAddressPool`, an `L2Advertisement` and the port 25 test
    (`externalTrafficPolicy: Local`), where the network allows it;
  - S3 through an ODF `ObjectBucketClaim` on the compact cluster, if it runs ODF;
  - optional: the multi-environment options of lsn-operator ADR-0010 (operators, MetalLB
    speakers and the Tuned profile on tainted pools).
- Out: the apps, production hardening, GPU.

## Tasks

- [ ] OKD variant of the `aws-ipi` target (OKD installer and release image, community
      catalogs) and of the `prerequisites` role (community operators instead of RHBK, the Red Hat
      cert-manager operator and the certified CloudNativePG).
- [ ] Decide where the compact cluster runs (open question below), then its target: AWS IPI
      with 3 masters schedulable, or a bare-metal / on-premises installer.
- [ ] MetalLB L2 and the port 25 test on the compact cluster, or the reason it cannot be shown.
- [ ] ODF and an `ObjectBucketClaim`, if the compact cluster runs ODF (lsn-operator WP-0009).
- [ ] Runs by the user, `check.yml` on both, lsn-operator installed and a `Suite` available.

## Done criteria

- Both clusters are built from the documented commands and pass `check.yml`.
- The list of OKD equivalents exists, with Keycloak and cert-manager tested.
- MetalLB L2 serves a TCP Service on port 25 with the client address preserved, or the reason
  it cannot be shown is recorded.

## Upstream contribution

None.

## Notes

- **Open question: where does the compact cluster run?** MetalLB L2 needs a bare-metal or
  vSphere network; a public cloud (AWS included) gives no ARP and no spare addresses in the node
  subnet. If the compact cluster runs on AWS, the AWS NLB is tested instead of MetalLB.
- ODF is not available on a single node; the compact cluster is where the OBC option is tested.
