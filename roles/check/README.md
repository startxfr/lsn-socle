# Role `check`

Read-only checks of an OpenShift cluster against what `lsn-operator` needs
([WP-0001](../../docs/wp/WP-0001-aws-ipi-sno-and-prerequisites.md) T6). It takes over the checks of
lsn-startx-context `preflight.sh` ([ADR-0005](../../docs/adr/ADR-0005-openshift-baseline-from-lsn-startx-context.md)
move 4) and adds those of day 2 ([ADR-0007](../../docs/adr/ADR-0007-day-2-through-argo-cd-and-helm-repository.md)).

It reads with `kubernetes.core.k8s_info` only and never reads a Secret. Each check is `PASS`, `WARN` or
`FAIL`; the report is printed and written to `<output dir>/check-report.txt`; the role fails when a
check is `FAIL`.

| Scope | Checks |
|---|---|
| `cluster` | OpenShift minor (default the one of `socle_openshift.version`), cluster version Available and not Failing, cluster operators, nodes Ready, allocatable capacity (default 15 vCPU and 55 GiB, the MVP on one node, a WARN only), one default StorageClass, the router domain, the catalogs READY |
| `day2` | the above, plus user workload monitoring, the SCC `lsn-opensearch`, the CRDs and the version each must serve (Keycloak `v2beta1`, CloudNativePG `v1`, cert-manager `v1`, OpenSearch `v1`, SuitePlatform `v1alpha1`), the Argo CD Applications Healthy and Synced (`OutOfSync` after a last sync that `Succeeded` is a WARN with the list), the `SuitePlatform` Available |

The reads are in `gather.yml`; the judgement, in `evaluate.yml`, works on plain facts and is tested
offline (`make test-check`).

All options: [meta/argument_specs.yml](meta/argument_specs.yml).
