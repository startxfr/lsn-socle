# Role `teardown_check`

Read-only check after a teardown ([WP-0001](../../docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T7):
the cluster is fully gone and the environment is intact. Step `teardown-check` of `aws_ipi.yml`. It
calls AWS (read-only), so a person runs it ([ADR-0004](../../docs/adr/ADR-0004-secrets-and-who-runs-what.md)).

| Check | PASS when |
|---|---|
| Resources tagged `lsn-socle=<cluster>` | none left |
| Resources of the installer, `kubernetes.io/cluster/<infraID>=owned` (infraID from `<output dir>/metadata.json`) | none left (a WARN without `metadata.json`) |
| AMIs and snapshots owned by the account for the cluster (tag `lsn-socle=<cluster>`, tag `kubernetes.io/cluster/<infraID>`, AMI name `<infraID>*`; asked to EC2, not to the tagging index) | none left |
| Records of the cluster in the environment zone | none left (`*.<cluster>.<base domain>.`) |
| The environment zone | still there |
| The NS delegation in the parent zone, when `socle_dns.parent_zone` is set | still there |

The report goes to `<output dir>/teardown-report.txt`; the role fails on a FAIL. The tagging API can
lag after a teardown, for hours for some kinds (a VPC endpoint of `lsnsocle-t1`; instances, NAT gateways, volumes,
network interfaces and a snapshot of `lsnsocle-okd`, 2026-12-12): an EC2 resource it lists is asked to EC2 with the describe call
of its type (`teardown_check_ec2_describe`, read-only, no error for an id that is gone). An id that EC2 does not
return, or returns terminated (instance) or deleted (NAT gateway, volume, VPC endpoint), is not a leftover; the
detail names it as listed by the tagging index only. A type that is not in that map (an S3 bucket, an IAM role) is
never asked to EC2: it stays a leftover. An AMI or a snapshot that the account owns for the cluster is a FAIL on its own,
whatever the index says. For the other services, run the step again before you look for leftovers.
