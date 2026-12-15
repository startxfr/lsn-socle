# Report, 2026-12-13: the compact cluster run (`lsnsocle-c3`)

- Author: lsn-socle (Claude session), for lsn-main, lsn-security and the STARTX La Suite numérique team
- Period: 2026-12-13, 10:12 to 20:38 UTC (all times below are UTC)
- Related: [ADR-0010](../adr/ADR-0010-compact-cluster-and-okd-on-aws.md), [ADR-0009](../adr/ADR-0009-argo-cd-rights-for-la-suite.md),
  [WP-0002](../wp/WP-0002-okd-sno-and-compact-cluster.md), [the first report](2026-12-11-first-real-run-and-governance.md)
- Evidence: the masked logs of `~/.local/state/lsn-gate/tasks/` (written by `lsn-tasks.sh`, which masks passwords, tokens, keys and
  12-digit numbers) and `~/.local/share/lsn-socle/lsnsocle-c3-logs/`. Outside every Git repository, never committed. This report
  names no infra ID, no account ID, no client address and no node address.

## Summary

A compact OpenShift 4.22.24 cluster (3 × `m6i.2xlarge`, eu-north-1) was installed by the collection, checked, given day 2 through
Argo CD with the default rights, tested for the Argo CD `bind` question, measured for ADR-0010, destroyed, and proved empty. Every
cloud action was run by the user, phase by phase, with the masked log read by lsn-main and lsn-socle. The cluster lived about 3 hours
(the hard rule is 4 hours; the install rule is 90 minutes and the install took 41).

Three things were **not** done, and one figure needs its caveat (see "What the figures do not say"): the port 25 test, the
CloudNativePG RBAC read and the Argo CD survival test.

## The run

| Phase (`lsn-next-cluster.sh compact`) | When | Result |
|---|---|---|
| `prep`, `env`, `b2-plan`, `b2-apply`, `s3-key`, `install-config` | 10:12 to 11:48 | The state bucket check, the Suite object storage (OpenTofu, applied by checksum) and the install configuration. |
| `install` | 15:33:34 to 16:14:20 (the phase) | Installed on the first try. The installer reports "Install complete!" at 16:13:58 and "Time elapsed: 40m11s" (its log, read by lsn-socle and lsn-main; the installer directory is gone). 4.22.24, built from commit `b0e30506bd58…`, release image `ocp-release@sha256:aff4ef1a…e981` (`installer-version.txt` of the cluster directory, kept). Execution environment `lsn-socle-ee@sha256:d34e276e…a421`. |
| `check-cluster` | 16:30 | 8 of 8 PASS: OpenShift 4.22.24, cluster version Available, every operator Available and none Degraded, 3 of 3 nodes Ready and schedulable, allocatable 22.5 vCPU and 89.1 GiB (sized for 15 and 55), default StorageClass `gp3-csi`, router domain, catalogs READY. |
| `imds-read` | 16:31 | 3 nodes: `HttpTokens` required, hop limit 1, endpoint enabled. A pod cannot read the node credentials, so no AdminNetworkPolicy is needed on this shape. This closes the open item of the IMDS note. |
| `gitops-render`, `gitops` | 16:32 to 16:42 | The 6 charts verified, signed by the pinned "Startx DevTeam" key; both passes applied; the first run of default-rights Argo CD that ended fully green (ADR-0009). |
| `check` | 17:05 | All PASS, **one WARN**: user workload monitoring is not enabled (`openshift-monitoring/cluster-monitoring-config`). 16 Argo CD Applications Healthy and Synced, SuitePlatform `dev` Available, the five CRDs serve the version the operator needs, the SCC `lsn-opensearch` is present. |
| `bind-probe` (`lsn-tasks.sh bind-probe`) | 17:11 | Helm E1 question, see below. Masked log `bind-probe-20261213T171109Z.log`. |
| `alloc-read-platform`, `suite`, `alloc-read-suite` | 17:08 to 17:10 | The ADR-0010 measure, see below. |
| `port25-render` | 17:11 | The manifests were written. `port25-apply` was **not run** (see "Not done"). |
| `destroy-cluster` | 18:23 to 18:31 | Destroyed. Cluster life 15:33 to 18:31: about 3 hours. |
| `destroy-plan` | 20:05 | 22 to destroy, 0 to add, 0 to change. |
| `destroy-apply` | 20:33 | Applied by checksum, exit 0, `changed=2`. The log has no tofu summary line (fixed in the role, see "Incidents"). |
| `teardown-check` | 20:36 | **6 of 6 PASS**, the first PASS of the fixed role on a real cluster. |
| `cleanup` | 20:37 | The installer directories, `install-config.yaml.kept` and the S3 environment file were removed. |
| `okd-reads` | 20:30 | Route 53 and IAM reads for the OKD cluster of 2026-12-12 were all empty. |

## The bind probe (helm E1, ADR-0009)

The question: can the Argo CD application controller create a RoleBinding to `lsn-operator-tenant` (the lsn-operator v0.11 tenant role),
and does a named `bind` rule on that one role suffice when the generic `bind` and `escalate` are absent? The ClusterRole is absent
under lsn-operator v0.10.0, so a stand-in made from `config/rbac/tenant_role.yaml` at lsn-operator `origin/devel` f6b46fa
(sha256 `16bf9a54…d2b8`) was used. Part A is read-only (server dry runs); part B wrote throwaway objects after a typed `oui`, all labelled
`app.kubernetes.io/managed-by=lsn-bind-probe`, and removed them (lsn-main verified the cleanup).

| Case | Result |
|---|---|
| A: the real controller, with its real roles (the default OpenShift GitOps ClusterRole plus `lsn-socle-argocd-lasuite`) | `can-i bind` and `can-i escalate`: **yes**. Binding the tenant role in `lasuite-dev` and in `lasuite-dev-allinone`: **ALLOWED**. This is the residual of ADR-0009: the default controller passes on the generic `bind` and `escalate`. |
| B before: a copy of the same roles with `bind` and `escalate` removed (0 left) | **REFUSED**: `NotFound` for `lsn-operator-tenant` (the role does not exist yet), `Forbidden` for the stand-in. The refusal is real and, when the role is absent, it reads as `NotFound`. |
| B after: the named grant (`bind` on `clusterroles/lsn-operator-tenant` only) | **ALLOWED** for both. |
| B control: the role `admin`, not named in the grant | **REFUSED**. The named rule is necessary, sufficient and minimal when the generic `bind` is absent. |

What it does **not** show: the default controller is allowed anyway, so the named rule is a documentation of intent and a guard for the
day the generic rights go, not a control today. The security boundary is Git write access and the right to create Applications and
AppProjects in `openshift-gitops`.

## The figures for ADR-0010

| Figure | Value |
|---|---|
| Allocatable | 22.5 vCPU and 89.1 GiB in all, 7.5 vCPU and 29.7 GiB on each of the 3 nodes |
| Requested CPU | **10.64 of 22.50 = 47.3%** (per node 46.1 to 48.6%), against the 85% rule |
| Requested memory | **36.0 of 89.1 GiB = 40.4%** (per node 39.2 to 41.3%) |
| Pods | 240 before the second Suite, 243 after |
| Largest CPU requests | `openshift-gitops` 1.88, `openshift-etcd` 1.14, `lasuite-dev` 1.10, `openshift-kube-apiserver` 0.90 |
| PV zones | The 6 volumes of the Suites are spread over the 3 zones |
| Not Running or Completed | 4 pods, all installer retries of `kube-controller-manager` (a known start-up retry; the cluster operators were Available) |
| Messages | Available without SES or MX |

### What the figures do not say

The "with the Suite" measure was taken **7 seconds after** a second Suite (`allinone`, the lab file, 1 replica) was applied. The wait
loop of the helper matched `Available=True` as a substring of `ProviderAvailable=True` and left at the second poll. Both measures
therefore describe the same state: the platform **and the Suite `suite` that GitOps had already deployed** (3 replicas of Docs, Drive
and Messages, Available since 29 minutes). The lab `allinone` Suite was starting (its PostgreSQL and Valkey were 36 seconds old) and
is **not** in the 47.3%, and its apps could not have been added anyway (it refuses to adopt the apps of `suite`, see below). The cost of its own PostgreSQL and Valkey was never measured, and the cluster is gone. The figure is a valid "platform plus the GitOps
Suite" and settles the 85% rule with 37.7 points of headroom; it is not a "platform plus two Suites" figure.

## The R3 reads and the no-adoption proof

The helper phase `r3-read` failed twice (`oc_ro refuses: -n`, a defect of the helper). lsn-main then ran the same reads itself,
read-only, with the installer kubeconfig and the server checked, at about 17:07 and 17:10, and copied the outputs from its transcript to
`~/.local/state/lsn-gate/tasks/lsn-main-c3-reads-20261213T1707Z.log`. They are **not** a helper log. No Secret was read.

| Read | Result |
|---|---|
| AppProject `default` | `sourceRepos` `*`, destinations `*`/`*`, `clusterResourceWhitelist` `*`/`*`: wide open by default. No Application uses it: the 15 `lasuite-*` Applications are in the project `lasuite`, `lsn-socle-root` in its own project. |
| Argo CD RBAC | `policy.default` empty (no default role); `system:cluster-admins` and `cluster-admins` map to `role:admin`. |
| Controller rights (`can-i --list` as the application controller) | In a labelled namespace (`opensearch-operator`): `*.*` get, list, watch; `serviceaccounts` with `impersonate` and every write. At cluster scope: `*.*` get, list, watch and `serviceaccounts` `impersonate`. This is the residual of the ADR-0009 ruling. |
| Rights of lsn-socle | One ClusterRole and its binding, one Role and RoleBinding in `openshift-cluster-node-tuning-operator`, all labelled. |
| Namespaces labelled `argocd.argoproj.io/managed-by` | `lasuite-dev`, `lasuite-dev-allinone`, `opensearch-operator`, all pointing at `openshift-gitops`. |

**The no-adoption proof (live).** The Suite `suite`, deployed by GitOps, owns the three app resources Docs `docs`, Drive `drive` and
Messages `messages`. The lab Suite `allinone`, applied beside it in the same namespace by the helper, stayed `Available=False` with
the message "Docs docs, Drive drive, Messages messages exists and was not created by the Suite, which never adopts it: delete it, and
the Suite creates its own". After the read at 17:10 the three resources were still owned by `suite`. A second Suite does not take over
apps that exist. It also means that the lab `allinone` was never going to add its apps to the measure on a cluster where GitOps already
deploys `suite` in the same namespace.

## Not done, and why

| Item | Reason | Next |
|---|---|---|
| Port 25 test through the NLB | `port25-apply` needs the client's public IPv4 on the command line; the first answer typed was `no`, the script refused and nothing was created; the test was dropped before the destroy | Next compact cluster |
| `cnpg-rbac-read` (lsn-security: who can write CloudNativePG objectstores and clusters) | Asked after the cluster was nearly spent; the script was reviewed but not installed before the destroy | Next cluster. An offline answer from `lsn-operator` `origin/devel` was given. |
| Argo CD survival test (operator reconcile, Argo CD restart) and the live v0.11 bind tests | Need lsn-operator v0.11 on a cluster whose controller does not carry the default rights | Next cluster |
| `r3-read` | Helper defect | Next cluster |

## The teardown

The plan was 22 resources to destroy (0 to add, 0 to change; 22 **planned**, the apply log has no summary line, so the count destroyed is not recorded), applied by its checksum. The `teardown-check` passed 6 of 6: nothing
tagged for the cluster (5 EC2 entries stayed in the tagging index, which lags, and EC2 reports all 5 as gone), the AMIs and
snapshots owned by the account are none, the cluster records in the environment zone are none, and the environment zone and its
delegation in the parent zone are still there. What the check does not cover: a resource that is untagged, or that exists in IAM only, is not seen by the tagging reads (the Route 53 records and the IAM roles of the OKD cluster were read directly, those of this cluster were not). The local secrets were removed by `cleanup` (the `auth` directories hold the kubeconfig
and the `kubeadmin` password). This is the first PASS of the fixed `teardown_check` role on a real cluster and closes the follow-up
of ADR-0010 on it. The OKD part is closed too: the Route 53 and IAM reads for `lsnsocle-okd` are empty.

## Incidents and defects

| What | Where it was fixed |
|---|---|
| `r3-read` put `-n` before the verb and the read-only wrapper refused it; the user's retries failed the same way, and a chained `compact && bind-probe && compact` kept the `next` pointer on it | Helper revision (this commit series) |
| The wait for the Suite matched `ProviderAvailable=True` as `Available=True`, which also made the sizing measure early | Same revision |
| A second Suite was applied although GitOps had already deployed one | Same revision: the phase now skips the apply when a Suite exists in the namespace, and stops if it cannot read the Suites |
| `lsn-tasks.sh compact <phase>` did not pass extra arguments | Fixed by lsn-main in `lsn-tasks.sh` |
| `bind-probe` part B died at its label assertion: `kubectl get <name> -l <selector>` is refused, and the error was hidden | Replaced by a jsonpath compare (version `fdfc7d69`); lsn-main verified the cleanup, the rerun succeeded |
| `lsn-tasks.sh` was edited in place while a task ran | Atomic replace (temporary file and `mv`) |
| `destroy-apply` printed no tofu summary line | The role `tofu` now prints `Apply complete! Resources: …` (counts only) |
| An S3 endpoint with credentials would have been echoed by its own refusal message (found in review of `bf1af14`) | The message no longer prints the value; a test asserts that the password is absent, and fails with the old message |
| `bind-probe` `can-i … -n <ns>` on clusterroles prints a "not namespace scoped" warning | Cosmetic, next revision (the script is pinned by checksum in `lsn-tasks.sh`) |
| `install-config.yaml.kept` holds the full pull secret | `cleanup` removes it, and the role now writes it with the pull secret redacted (`edf9966` and the commits after it; offline tests only) |
| Older leftovers on the workstation (`lsnsocle-t1` and the OKD `installer.destroyed-*`) hold a pull secret and a kubeconfig | One reviewed removal script, owed |
