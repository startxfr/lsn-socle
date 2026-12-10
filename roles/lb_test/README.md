# Role `lb_test`

Throwaway test of inbound TCP on port 25 through the cloud load balancer (an AWS NLB), because MetalLB
L2 cannot work in a VPC ([WP-0002](../../docs/wp/WP-0002-okd-sno-and-compact-cluster.md)). From
lsn-startx-context `environments/openshift/tests/port25-nlb.yaml`.

| `lb_test_action` | What it does | Writes to the cluster |
|---|---|---|
| `render` | Writes the manifests to `<output dir>/lb-test/`. | no |
| `apply` | A namespace, a TCP server that answers with the client address it sees, a Service of type `LoadBalancer` (NLB, `externalTrafficPolicy: Local`, ports 25 and 8025 to 2525) open to `socle_test_source_cidr` only; waits for the NLB. | yes |
| `read` | Waits for the NLB hostname and prints how to test it (`nc <host> 25`). | no |
| `delete` | Deletes the Service first (its NLB), then the namespace. | yes |

`apply` requires the client address as a narrow CIDR, on the command line
(`EXTRA='-e socle_test_source_cidr=<your public IP>/32'`); it is never written in a committed file.
