# Target `state-bucket`

The S3 bucket that holds the OpenTofu state of one environment
([ADR-0003](../../../../docs/adr/ADR-0003-opentofu-state-on-s3.md)): versioned, encrypted (SSE-S3,
or a KMS key), public access blocked, TLS only, old state versions expired after 365 days, and
`prevent_destroy`. Tagged `lsn-socle-environment=<environment>`, not with a run tag: it outlives the runs.

Run once per environment by a person, with `playbooks/state_bucket.yml` and an environment file
([example](../../../../examples/environment.yml.example)), cloud credentials from `AWS_PROFILE`:

1. `-e socle_step=bootstrap-plan`: plan on a local state, in
   `~/.local/share/lsn-socle/environments/<environment>/tofu/`. Read the plan text it names.
2. `-e socle_step=bootstrap-apply -e tofu_apply_sha256=<printed by step 1>`: create the bucket.
3. `-e socle_step=migrate`: copy the local state into the bucket (key
   `environment/state-bucket.tfstate`). Then `-e socle_step=plan` must show no change; the local
   state file can then be deleted by the person.

The provider refuses any account other than `socle_aws.account_id`.
