# Role `teardown_check`

Read-only check after a teardown ([WP-0001](../../docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T7):
the cluster is fully gone and the environment is intact. Step `teardown-check` of `aws_ipi.yml`. It
calls AWS (read-only), so a person runs it ([ADR-0004](../../docs/adr/ADR-0004-secrets-and-who-runs-what.md)).

| Check | PASS when |
|---|---|
| Resources tagged `lsn-socle=<cluster>` | none left |
| Resources of the installer, `kubernetes.io/cluster/<infraID>=owned` (infraID from `<output dir>/metadata.json`) | none left (a WARN without `metadata.json`) |
| Records of the cluster in the environment zone | none left (`*.<cluster>.<base domain>.`) |
| The environment zone | still there |
| The NS delegation in the parent zone, when `socle_dns.parent_zone` is set | still there |

The report goes to `<output dir>/teardown-report.txt`; the role fails on a FAIL. The tagging API can
lag a few minutes after a teardown: run the step again before you look for leftovers.
