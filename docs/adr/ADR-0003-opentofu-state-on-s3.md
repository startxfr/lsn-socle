# ADR-0003: OpenTofu state in one S3 bucket per environment

- Status: accepted
- Date: 2026-12-10
- Deciders: STARTX La Suite numérique team (user decision of 2026-12-10)
- Related: [ADR-0002](ADR-0002-ansible-collection-layout.md), [ADR-0004](ADR-0004-secrets-and-who-runs-what.md)

## Context and problem

OpenTofu keeps a state per root module. Lost, it leaves cloud resources that nothing manages;
shared without locking, two runs can corrupt it. It may also contain sensitive values
(generated passwords, keys). We need a place for it that is safe, locked and usable by
the team and later by CI.

## Considered options

1. Local state only, on the machine of the person who runs the tools.
2. One S3 bucket per environment (an AWS account, or a customer), with native locking.
3. No default: each user brings their own backend configuration.

## Decision

Chosen option 2.

- **One bucket per environment**, in the account of that environment: versioning on,
  encryption at rest, public access blocked, TLS required by bucket policy.
- **Locking** with the S3 native lock file (`use_lockfile = true`, OpenTofu 1.10+); no
  DynamoDB table.
- **One key per cluster and root module:** `<cluster>/<target>.tfstate`.
- **Bootstrap:** a small module (`extensions/tofu/modules/state_bucket`) creates the bucket with
  a local state, run once per environment by a person; its own state is then migrated into the
  bucket.
- **Backend settings** (bucket, region, key) are passed at `init` from the environment file,
  never written in the collection. Roots declare no backend block: the `tofu` role writes it in
  the work directory (`local` for the bootstrap, `s3` otherwise), so the state bucket moves from its
  local state into itself with `-migrate-state` (WP-0001 T3, 2026-12-10).
- **Other clouds:** the same rule with their native object storage when their target comes
  (an S3-compatible bucket where it exists); decided in the WP of that target.

## Consequences

- Good: state is versioned, locked and recoverable; CI can use it later.
- Bad: each environment needs a bootstrap step before its first cluster.
- Bad: reading the bucket gives the sensitive values of the state: access to it is limited
  to the people who run the tools for that environment.
- Follow-up: the `state_bucket` module and its bootstrap procedure are WP-0001 tasks.
