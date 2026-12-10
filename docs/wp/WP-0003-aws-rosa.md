# WP-0003: ROSA, OpenShift managed on AWS

- Status: draft
- Owner: lsn-socle (Claude session, coordinated by lsn-main); cloud runs by Christophe Larue
- Created: 2026-12-10 · Updated: 2026-12-10
- Related: [WP-0001](WP-0001-aws-ipi-sno-and-prerequisites.md), [ADR-0002](../adr/ADR-0002-ansible-collection-layout.md),
  [ADR-0007](../adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md), README roadmap step 1

## Objective

A ROSA cluster (Red Hat OpenShift Service on AWS, hosted control planes) is created from the
collection with OpenTofu, then gets day 2 through Argo CD and passes `check`, as the IPI target does.

## Scope

- In: a target `aws-rosa` (OpenTofu root with the official ROSA provider: account roles, OIDC config,
  operator roles, the cluster and its machine pool), its playbook steps (plan, apply, destroy), the
  admin access written outside every repository, then the existing `gitops` and `check` roles.
- Out: ROSA classic (only hosted control planes), a private cluster or PrivateLink, an existing VPC
  of a customer (later), the Red Hat subscription and billing setup (the user's).

## Tasks

- [ ] T1 OpenTofu root `targets/aws-rosa`: provider pinned, roles and OIDC config, cluster, a machine
      pool sized for the suite, run tag on every resource; the OCM token stays a local file (ADR-0004).
- [ ] T2 Playbook `aws_rosa.yml` with the steps of `aws_ipi.yml` that apply (plan, apply, gitops, check,
      destroy), the kubeconfig and the admin login written to the output directory; offline tests.
- [ ] T3 A run by the user on the lab account (a throwaway cluster), `check` `day2`, the cost per hour, a
      full teardown verified by tag.

## Done criteria

- A ROSA cluster built from the documented commands passes `check` (scope `day2`), and its teardown
  leaves no resource of the run.

## Upstream contribution

None.

## Notes

- ROSA needs the ROSA service enabled in the AWS account and a Red Hat account linked to it: a
  decision and an action of the user before T3.
- ROSA has the Red Hat catalogs, so day 2 follows the OCP path of ADR-0007 unchanged.
