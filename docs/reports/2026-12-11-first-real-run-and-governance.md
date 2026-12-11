# Report, 2026-12-10 and 11: from an empty repository to the first real cluster

- Author: lsn-socle (Claude session), for lsn-main and the STARTX La Suite numérique team
- Period: 2026-12-10, then the night of 2026-12-10 to 11 (UTC)
- Related: [WP-0001](../wp/WP-0001-aws-ipi-sno-and-prerequisites.md), [WP-0002](../wp/WP-0002-okd-sno-and-compact-cluster.md),
  [ADR-0001 to ADR-0007](../adr/README.md), the proposed ADR-0008 (releases, not committed yet)

## Summary

In two days, `lsn-socle` went from an empty repository to an OpenShift 4.22 single node installed on AWS
by the collection itself: `lsnsocle-t1`, in eu-north-1, after a 40-minute install on the first real
run (2026-12-11, 01:17 UTC). That is 72 commits on `devel`, all signed and reviewed by lsn-main before
each push. Every cloud action was run by the user, after a review of its plan. The rest of WP-0001 T7
(checks, day 2, teardown) was still running when this report was written.

## What exists now

| Area | State |
|---|---|
| Collection `startx.lasuite_socle` | Roles `tofu`, `openshift_install`, `gitops`, `check`, `lb_test`, `teardown_check`; playbooks `state_bucket`, `dns_zone`, `aws_ipi`, `gitops`, `check`, `tofu` |
| OpenTofu | Modules `state_bucket`, `dns_zone`, `suite_s3`; roots `state-bucket`, `dns-zone`, `aws-ipi`; offline `tofu test` with mocked providers |
| Execution environment | UBI 10, Python 3.14, ansible-core 2.22, pinned and checksummed tools (tofu 1.13.11, oc and openshift-install 4.22.24, helm 3.22.2, aws-cli 2.35.6); published from `devel` and pinned by digest |
| Day 2 | Argo CD from the published `cluster-argocd` 21.3.467 (`lsn-operator` v0.8.1), two passes, takeover of the operator's ArgoCD, one root Application |
| OKD and compact | Code done offline (WP-0002 T1, T2, T6 code): OKD installer with a verified signature, sizing per shape, the port 25 test through the NLB |
| Docs | Architecture, environment-file reference, compatibility, glossary, SECURITY, CONTRIBUTING, first-run guide, troubleshooting (with lsn-documentaliste) |

## The first real runs (user, reviewed by lsn-socle and lsn-main)

| Step | Result |
|---|---|
| Part A: state bucket | Plan of 7 resources reviewed, applied, state migrated into the bucket |
| Part A: DNS | Zone `lsnsocle.startx.fr` and **one** NS record in the production zone `startx.fr` (plan of 2 read line by line), resolving |
| B2: cluster resources | Plan of 22 resources reviewed (3 private, encrypted, TLS-only buckets; CORS on 2; an IAM user limited to them), applied |
| B2: S3 access key | Written by the user straight into a 600 file; lsn-socle checked its mode and size only, never its content |
| B3: install-config | Reviewed through `grep -v pullSecret`: the pull secret never reached a chat |
| B3: install | Done in 40 min 26 s; a second, concurrent start was refused by the `metadata.json` guard |

## Process improvements

- **Only the plan that was read is applied.** Every apply takes the SHA-256 of a saved plan. lsn-socle reads the plan
  text before the user applies it, and a plan in a production zone must show only the expected record.
- **The image under test is the image used.** The execution environment is pinned by digest; `make ee-pin` proposes the
  next pin only after a green CI and never commits. Each pin was pulled and checked (`make ee-check`) before it was sent.
- **Faults are found before a cluster exists.**
  - `make test-gitops-chart` renders the published chart exactly as the role installs it. It found three faults that a
    first apply would have hit: an OperatorGroup and a ConsolePlugin removed by pass 2, a Namespace Helm could not
    own, and an ArgoCD Helm could not take over.
  - An offline test against the real OKD checksum file found a regular expression that never matched: the first install
    would have stopped on "No checksum".
- **Earlier refusals with clearer messages**, each one found on a real run:
  - an account ID with dashes is refused in the dry run;
  - `make run` warns when `AWS_PROFILE` is not set, and prints the profile and account it checked;
  - a second install says that one may already be running.
- **Teardown is checked, not assumed.** `teardown-check` lists what is left of the cluster by tag, and checks that the
  environment's zone and its delegation are intact.
- **Failures are diagnosable without leaking.** An install or destroy failure shows at most 30 lines of the log, without
  any line that may hold a password, a token or a pull secret; tested with a fake log.
- **State operations are guarded.** `state-list` is read-only; `unlock` needs the lock ID typed twice.

## Audit and traceability

- Every commit is signed, follows Conventional Commits, was scanned by gitleaks, and was reviewed by lsn-main before its
  push. The first false positive got `gitleaks:allow`, with lsn-main's approval.
- Every cloud change has a reviewed plan, a SHA-256 and an apply bound to it. The WPs record the runs with their dates:
  WP-0001 T3 done, T4 and T5 with the evidence of the first run.
- Secrets never entered the repository, the image, a chat or a peer message. Since 2026-12-11, the lab account ID is not
  written in any repository file, commit or peer message either. One peer message had carried it; that was caught and the
  rule recorded.
- The release design (ADR-0008, proposed) adds `make release-check`. It proves, file by file, that the image to publish
  holds exactly the tagged collection, so nothing is rebuilt between the test and the release.

## Governance

| Decision | Where |
|---|---|
| An execution environment, and ansible-navigator as the only way to run playbooks | ADR-0006 |
| Day 2 through Argo CD and the STARTX helm-repository; never a per-Application version override; a new `lsn-operator` arrives with a new `cluster-argocd` release, in one commit | ADR-0007 |
| Releases: GitHub Releases plus the signed image, Galaxy only at `v1.0.0` and with the user's decision; gates adapted from lsn-startx-context ADR-0023 | ADR-0008, proposed; publishing waits for the user's go |
| Who runs what: agents never call a cloud API nor read a secret; the user runs each apply after review; agents do not run git-cliff (a user step) | ADR-0004, `docs/releasing.md` |
| Each step of a run is reviewed by lsn-socle, then by lsn-main for production-sensitive plans | this report, WP-0001 |

Permission refusals were respected and reported, never worked around: a download of git-cliff, and a removal command the
safety check could not read.

## Lessons

- A backslash in a regular expression inside a folded YAML block reaches Jinja doubled and never matches. Use `[.]`,
  and test against real files.
- Never truncate lint output: a `head` hid errors once and turned CI red. `ansible-lint` now runs in a Python 3.13
  container, because the workstation tools are older.
- Render the published chart before the first apply. Three faults were found that way, not on a cluster.
- Real runs find what offline tests do not: the account ID format, the missing profile, a concurrent install.

## Open items

- **T7, still running:** B4 `check-cluster`, B5 day 2 and `check`, then the teardown and `teardown-check`. The cluster
  costs money until the teardown.
- **The pin of the 21.3.467 image** (`ed3b101`), after its CI; then the user does a `git pull` before the day-2 step.
- **Item 4, the `v0.1.0` release:** drafted and approved by lsn-main, committed after T7 passes. Publishing needs the
  user's go, and the user runs `make changelog`.
- **For the user:** enable private vulnerability reporting on GitHub; set the Quay retention of the `devel-*` tags.
- **WP-0002:** the OKD single-node run (install and checks can run now; day 2 waits for the OKD chart variants), then the
  compact cluster on AWS.
