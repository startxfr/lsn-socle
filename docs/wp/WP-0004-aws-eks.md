# WP-0004: EKS, the first managed Kubernetes

- Status: draft
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-10
- Related: [WP-0001](WP-0001-aws-ipi-sno-and-prerequisites.md), [ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)
  (day 2 through Argo CD is for OpenShift and OKD only), README roadmap step 3

## Objective

An EKS cluster is created from the collection with OpenTofu, with what lsn-operator needs on a plain
Kubernetes (a default StorageClass, an ingress, cert-manager, CloudNativePG, a Keycloak operator, the
OpenSearch operator), and `check` has a Kubernetes scope that it passes.

## Scope

- In: a target `aws-eks` (OpenTofu root: VPC, EKS cluster, a managed node group, the EBS CSI driver and
  a default gp3 StorageClass, an ingress controller with the AWS load balancer), the suite prerequisites
  on Kubernetes, a `check` scope for Kubernetes (no ClusterVersion, no SCC, no OpenShift catalogs).
- Out: Fargate, Karpenter, a private cluster, an existing VPC of a customer (later). How day 2 is
  installed on Kubernetes is a decision of this WP (ADR-0007 keeps lsn-operator's `install.yaml` plus
  upstream charts on Kubernetes for now; revisit it here).

## Tasks

- [ ] T1 Decide the day-2 path on Kubernetes (Argo CD with Kubernetes variants of the helm-repository
      charts, or lsn-operator's `install.yaml` and the upstream charts), in an ADR.
- [ ] T2 OpenTofu root `targets/aws-eks` and playbook `aws_eks.yml` (plan, apply, kubeconfig outside
      every repository, prerequisites, check, destroy), run tag on every resource; offline tests.
- [ ] T3 A run by the user on the lab account, `check` passing on Kubernetes, lsn-operator installed and
      a `Suite` available, the cost per hour, a teardown verified by tag.

## Done criteria

- An EKS cluster built from the documented commands passes `check` (Kubernetes scope), lsn-operator
  deploys a `Suite` on it, and its teardown leaves no resource of the run.

## Upstream contribution

None.

## Notes

- lsn-operator runs on Kubernetes 1.33 and later (its bundle's `minKubeVersion`); pin an EKS version
  that its compatibility matrix covers.
