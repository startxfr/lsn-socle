# ADR-0001: Record decisions as ADRs and work as WPs

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team
- Related: lsn-startx-context [ADR-0001](https://github.com/startxfr/lsn-startx-context/blob/main/docs/adr/ADR-0001-record-architecture-decisions.md),
  [ADR-0024](https://github.com/startxfr/lsn-startx-context/blob/main/docs/adr/ADR-0024-lsn-socle.md)

## Context and problem

`lsn-socle` is a STARTX project with no upstream equivalent. lsn-startx-context ADR-0024 records
that the project exists and leaves its internal decisions to this repository, as for
`lsn-operator`. We need a place for them.

## Considered options

1. Record the decisions of `lsn-socle` in lsn-startx-context.
2. Record them here, with the same formats as lsn-startx-context.

## Decision

Chosen option 2.

- **ADR**: light [MADR](https://adr.github.io/madr/), [template](template.md),
  `docs/adr/ADR-NNNN-kebab-title.md`, listed in [README.md](README.md).
- **WP**: [template](../wp/template.md), `docs/wp/WP-NNNN-kebab-title.md`, listed in
  [docs/wp/README.md](../wp/README.md).
- English, Conventional Commits (`docs(adr): …`), signed commits, work on `devel`
  (lsn-startx-context ADR-0016 and ADR-0019).
- A decision of this repository that changes lsn-startx-context (its roadmap, its WPs, the
  OpenShift baseline it still holds) is proposed there through the coordinating session.

## Consequences

- Good: the decisions sit next to the code they govern.
- Bad: two places to read; lsn-startx-context ADR-0024 links here to keep them connected.
