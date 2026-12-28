#!/bin/sh
# First step of a cluster run: no other cluster may exist in the region (user condition of 2026-12-19). A person runs it, with the AWS profile of the lab: it
# only READS (describe-* calls of EC2, ELBv2 and ELB), it creates, changes and deletes nothing, and no agent runs it (ADR-0004). Run it as is, not in a pipe:
# a pipe hides its exit code.
#
# What counts as another cluster (exit 1): any instance, Elastic IP, NAT gateway, VPC or load balancer that carries a mark of a cluster: a tag key
# kubernetes.io/cluster/<id> (OpenShift, Kubernetes), eks:cluster-name, alpha.eksctl.io/cluster-name, KubernetesCluster,
# sigs.k8s.io/cluster-api-provider-aws/cluster/<id> (Cluster API, which the installer uses since OpenShift 4.16), red-hat-clustertype or
# api.openshift.com/name (ROSA), the tag key lsn-socle (what this repository creates), or a Name that starts with lsnsocle-; and any VPC that is not the
# default VPC of the region. Tag keys are compared without case and blanks.
# A resource that is being destroyed still counts (an instance shutting down, a NAT gateway deleting or failed): only terminated and deleted ones are gone.
# The only exception is the cluster named by --keep-cluster, which takes the NAME of the cluster (socle_cluster_name), not its infrastructure id: the ids
# <name>-<5 characters> of the installer (in the keys kubernetes.io/cluster/<id> and sigs.k8s.io/cluster-api-provider-aws/cluster/<id>), and the marks
# whose value is exactly <name>.
# The installer maps every character outside [A-Za-z0-9-] to a dash and collapses dashes: a cluster made by hand (without the lsn-socle tag) whose name
# differs from <name> only by a '.' or a double dash in place of a dash gets the same id and is spared (residual); the clusters of this repository carry
# lsn-socle=<name>, and one of another value beside a kept id makes it count. When the kept cluster exists too, such a foreign one is refused as a second
# install of the same name.
# When resources of more than one id <name>-<5 characters> exist (a leftover of an earlier install of the same name), the check refuses. Without
# --keep-cluster, every cluster counts. A resource with none of these marks (a reserved Elastic IP, an instance outside a cluster) is not counted.
# Not seen: a cluster with none of these marks in the default VPC, and an EKS control plane without nodes there. Not checked: that the profile is the
# account the run creates in (the run itself checks it).
#
# It fails closed (exit 2, nothing judged): no AWS_PROFILE, a value with a line break or another character than allowed, an answer that is not the expected
# JSON, an item without the keys the judgement needs, tags under another key, a second description of one load balancer, a truncated answer (any key
# with next or marker in its name), a failed call, more than 15 minutes in all, any error. aws and python are found on the absolute entries of PATH only;
# aws runs with an empty environment (HOME, PATH, LC_ALL=C, and the profile files AWS_CONFIG_FILE and AWS_SHARED_CREDENTIALS_FILE when given) and with
# --profile and --region; credentials, an endpoint or a CA bundle set in the shell are refused. The output never holds a tag value: a resource is named by
# a fixed word (a cluster of this repository is named lsnsocle-..., another one is not named), a state by a known word, the profile only when it holds no
# number of 3 digits or more. --keep-cluster takes a name of 2 to 19 characters without a double dash (the installer cuts longer names).
#
# usage: AWS_PROFILE=<profile> sh scripts/no-other-cluster.sh [--keep-cluster <name>] [region]     (default region: eu-north-1)
#        sh scripts/no-other-cluster.sh --dry-run [--keep-cluster <name>] [region]               (prints the calls, runs none)
#        sh scripts/no-other-cluster.sh --help
# exit: 0 no other cluster, 1 at least one (the run must not start), 2 the check could not judge.
set -eu
umask 077
LC_ALL=C; export LC_ALL

fail() { echo "no-other-cluster: $*" >&2; exit 2; }
# PATH first, with builtins only, before any program is run: its absolute entries, on which every tool of this script is looked up (round 10, A3, A3b: a
# ./python3, ./grep, ./tr or ./wc of the current directory was run through a relative or empty entry)
case ${PATH:-} in ''|*[!\ -~]*) fail "PATH is empty or has a character that is not allowed" ;; esac
[ "${#PATH}" -le 4000 ] || fail "PATH is longer than 4000 characters"
CLEAN_PATH=; old_ifs=$IFS; IFS=:; set -f
for dir in $PATH; do
  case $dir in /*) CLEAN_PATH=${CLEAN_PATH:+$CLEAN_PATH:}$dir ;; esac
done
IFS=$old_ifs; set +f
[ -n "$CLEAN_PATH" ] || fail "PATH holds no absolute directory"
# and those entries follow the rules of make run (round 11 on 4e51ca6, S12): none is, or reaches, a directory of lsn-socle that the containers of the
# runs write, none is under /proc, none holds a ~ or a % (scripts/run-rules.sh, whose tools come from /usr/bin:/bin). aws and python3 are judged the
# same way once found.
RUN_PATH=$CLEAN_PATH
case $0 in */*) rules_dir=${0%/*} ;; *) rules_dir=. ;; esac
[ -r "$rules_dir/run-rules.sh" ] || fail "scripts/run-rules.sh is not found next to this script"
PATH=/usr/bin:/bin
# shellcheck source=scripts/run-rules.sh
. "$rules_dir/run-rules.sh"
path_rules
PATH=$CLEAN_PATH; export PATH
# matches <value> <pattern>: the whole value, not empty, on one line, in the C locale (grep judges line by line: a second line would pass; round 10, A1)
matches() {
  case $1 in ''|*'
'*) return 1 ;; esac
  printf '%s\n' "$1" | LC_ALL=C grep -Eq "$2"
}

DRY=
KEEP=
REGION=
while [ $# -gt 0 ]; do
  case "$1" in
    --help|-h) sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    --dry-run) DRY=1 ;;
    --keep-cluster) [ $# -ge 2 ] || fail "--keep-cluster takes a cluster name"; KEEP=$2; shift ;;
    -*) fail "unknown option (see --help)" ;;
    *) [ -z "$REGION" ] || fail "one region only"; REGION=$1 ;;
  esac
  shift
done
REGION=${REGION:-eu-north-1}
matches "$REGION" '^[a-z]{2}-[a-z]+-[0-9]$' || fail "the region is not a region name"
# The installer cuts a cluster name to 21 characters and trims the dashes at the end before it adds its suffix (generateInfraID, openshift/installer
# release-4.22, pkg/asset/installconfig/clusterid.go): a name of 20 or 21 characters cannot be told from a longer one that starts the same (round 10, A8).
# 2 to 19 characters, no double dash: then the id <name>-<5 characters> belongs to that name only.
if [ -n "$KEEP" ]; then
  matches "$KEEP" '^[a-z][a-z0-9-]{0,17}[a-z0-9]$' || fail "the cluster to keep is not a cluster name of 2 to 19 characters ([a-z0-9-])"
  case $KEEP in *--*) fail "the cluster to keep has a double dash, which the installer changes" ;; esac
fi

CALLS='ec2 describe-instances|ec2 describe-addresses|ec2 describe-vpcs|ec2 describe-nat-gateways|elbv2 describe-load-balancers|elbv2 describe-tags|elb describe-load-balancers|elb describe-tags'
if [ -n "$DRY" ]; then
  # the values are printed by printf, never pasted into a program (round 10, A1b: the region went into a sed script)
  printf 'dry run: nothing is called. A real run reads, in %s, with --profile <AWS_PROFILE> and an empty environment:\n' "$REGION"
  old_ifs=$IFS; IFS='|'
  for call in $CALLS; do printf '  aws --profile <profile> --region %s --output json %s\n' "$REGION" "$call"; done
  IFS=$old_ifs
  printf '(describe-tags with the load balancers found, 20 at a time)\nand keeps: %s\n' "${KEEP:-no cluster (every cluster counts)}"
  exit 0
fi
[ -n "${AWS_PROFILE:-}" ] || fail "AWS_PROFILE is required: the check reads one named profile, never the variables of the shell"
matches "$AWS_PROFILE" '^[A-Za-z0-9._@][A-Za-z0-9._@-]{0,99}$' || fail "AWS_PROFILE has a character that is not allowed, or starts with -"
# credentials or an endpoint in the shell would be another account or another API than the profile says: refused, not only left out (round 10)
for name in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_ENDPOINT_URL AWS_ENDPOINT_URL_EC2 AWS_ENDPOINT_URL_ELASTIC_LOAD_BALANCING \
            AWS_ENDPOINT_URL_ELASTIC_LOAD_BALANCING_V2 AWS_CA_BUNDLE; do
  eval "[ -z \"\${$name:-}\" ]" || fail "$name is set in the shell: unset it, the check reads the profile of your AWS files only"
done
matches "${HOME:-}" '^/[A-Za-z0-9._/-]{0,300}$' || fail "HOME is not an absolute path of allowed characters"
AWS=$(command -v aws) || fail "the aws command is not found"
PY=$(command -v python3 || command -v python) || fail "python3 is not found (it reads the answers of aws)"
case "$AWS" in /*) [ -f "$AWS" ] && [ -x "$AWS" ] || fail "the aws command is not a file" ;; *) fail "the aws command is not a file" ;; esac
case "$PY" in /*) [ -f "$PY" ] && [ -x "$PY" ] || fail "python3 is not a file" ;; *) fail "python3 is not a file" ;; esac
PATH=/usr/bin:/bin
program_rules "the aws command" "$AWS"
program_rules python3 "$PY"
PATH=$CLEAN_PATH
# env runs the check and its exit status is the verdict: it comes from /usr/bin or /bin, never from PATH (round 13, B5: an env planted on PATH, whose
# directory passes the rules, printed a PASS of its own and exited 0)
if [ -f /usr/bin/env ] && [ -x /usr/bin/env ]; then ENV_CMD=/usr/bin/env
elif [ -f /bin/env ] && [ -x /bin/env ]; then ENV_CMD=/bin/env
else fail "the env command is not found in /usr/bin or /bin"
fi
# env reads a word with = as an assignment (round 10, A10)
case "$ENV_CMD$AWS$PY" in *=*) fail "the path of env, aws or python3 holds a =" ;; esac
# the command, word by word: no value is split or read as a command (round 10, A1a: a line break in AWS_CONFIG_FILE ran a program). No credentials from the
# instance metadata or /etc/boto.cfg when the profile has none (round 10, A9: on an EC2 host the role of the instance would be another account).
set -- "$ENV_CMD" -i "HOME=$HOME" "PATH=$CLEAN_PATH" LC_ALL=C AWS_EC2_METADATA_DISABLED=true BOTO_CONFIG=/dev/null
for name in AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE; do
  eval "value=\${$name:-}"
  [ -n "$value" ] || continue
  matches "$value" '^/[A-Za-z0-9._/-]{1,300}$' && [ -f "$value" ] || fail "$name is not the absolute path of a file"
  set -- "$@" "$name=$value"
done

exec "$@" "$PY" -I -c '
import json, os, re, subprocess, sys, time

aws, region, profile, keep = sys.argv[1:5]
ENV = {"HOME": sys.argv[5], "PATH": sys.argv[6], "LC_ALL": "C", "AWS_EC2_METADATA_DISABLED": "true", "BOTO_CONFIG": "/dev/null"}
ENV.update({k: v for k, v in os.environ.items() if k in ("AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE")})
DEADLINE = time.monotonic() + 900
STATES = {"pending", "running", "stopping", "stopped", "shutting-down", "available", "deleting", "failed", "active", "provisioning",
          "active_impaired"}
NAME_KEYS = ("eks:cluster-name", "eks:eks-cluster-name", "alpha.eksctl.io/cluster-name", "kubernetescluster", "api.openshift.com/name",
             "elbv2.k8s.aws/cluster")
CAPA = "sigs.k8s.io/cluster-api-provider-aws/cluster/"
KUBE = "kubernetes.io/cluster/"


def cannot(text):
    print("no-other-cluster: " + text + " Nothing was judged.", file=sys.stderr)
    sys.exit(2)


def call(service, command, key, extra=()):
    left = DEADLINE - time.monotonic()
    if left <= 0:
        cannot("the calls took more than 15 minutes.")
    argv = [aws, "--profile", profile, "--region", region, "--output", "json", service, command, *extra]
    try:
        done = subprocess.run(argv, env=ENV, stdin=subprocess.DEVNULL, capture_output=True, timeout=min(300, left), check=False)
    except (OSError, subprocess.TimeoutExpired):
        cannot(f"aws {service} {command} did not run or did not end.")
    if done.returncode != 0:
        cannot(f"aws {service} {command} failed: no profile, no right to read, or no network.")
    try:
        answer = json.loads(done.stdout)
    except ValueError:
        cannot(f"aws {service} {command} did not answer JSON.")
    if not isinstance(answer, dict) or not isinstance(answer.get(key), list):
        cannot(f"aws {service} {command} did not answer a list {key}.")
    if any(re.search("next|marker", str(k), re.I) for k in answer):
        cannot(f"aws {service} {command} answered one page only.")
    if not all(isinstance(item, dict) for item in answer[key]):
        cannot(f"aws {service} {command} answered an item that is not an object.")
    return answer[key]


def tags_of(item):
    """The tags of an item: (key without case and blanks, value, key as written); only under Tags (absent means none)."""
    other = [k for k in item if str(k).strip().lower() in ("tags", "tagset", "tag") and k != "Tags"]
    if other:
        cannot("a resource has tags under another key than Tags.")
    tags = item.get("Tags", [])
    if tags is None:
        tags = []
    if not isinstance(tags, list) or not all(isinstance(t, dict) and isinstance(t.get("Key"), str) for t in tags):
        cannot("a resource has tags that are not a list of keys.")
    return [(t["Key"].strip().lower(), t["Value"] if isinstance(t.get("Value"), str) else "", t["Key"]) for t in tags]


def cluster_label(cluster):
    # no name of another cluster is printed (a customer or project name): only that a cluster of this repository is one
    return "cluster lsnsocle-..." if str(cluster).startswith("lsnsocle-") else "a cluster of another name"


def state(value):
    return value if value in STATES else "?"


kept_ids = set()
kept_vpcs = []


def kept_id(cluster_id):
    return bool(keep) and re.fullmatch(re.escape(keep) + r"-[a-z0-9]{5}", cluster_id) is not None


def judge(tags, vpc_default=None):
    """None when the resource is not another cluster, else a label made of fixed words."""
    names = [v.strip().lower() for k, v, _o in tags if k in NAME_KEYS]
    rosa = any(k == "red-hat-clustertype" for k, _v, _o in tags)
    owners = [v.strip().lower() for k, v, _o in tags if k == "lsn-socle"]
    named = [v.strip().lower() for k, v, _o in tags if k == "name"]
    # a kept id is written as the installer writes it (lowercase, no blank), and no lsn-socle tag of another value sits beside it (round 10, A-F1: an
    # uppercase key was spared; so was a cluster of this repository whose name differs from <name> only by a dot or a double dash in place of a dash,
    # which the installer maps to the same id: its lsn-socle tag tells it apart)
    owners_ok = all(keep and o == keep for o in owners)
    # the keys of the installer name the infrastructure id, not the cluster name: kubernetes.io/cluster/<id>, and since OpenShift 4.16 (Cluster API)
    # sigs.k8s.io/cluster-api-provider-aws/cluster/<id> on what it creates: instances, VPC, NAT gateway, its Elastic IP, the load balancers of the API
    # (round 13: a kept cluster made by the installer was refused, its Cluster API key read as a name)
    ids = [(k[len(p):], o == k and owners_ok) for k, _v, o in tags for p in (KUBE, CAPA) if k.startswith(p)]
    kept_here = [i for i, exact in ids if exact and kept_id(i)]
    kept_ids.update(kept_here)
    mine = bool(kept_here) or any(keep and n == keep for n in names + owners)
    other = [i for i, exact in ids if not (exact and kept_id(i))] + [n for n in names if not (keep and n == keep)]
    if other:
        return cluster_label(sorted(other, key=lambda i: not i.startswith("lsnsocle-"))[0])
    if rosa and not mine:
        return "a ROSA cluster"
    if any(not (keep and o == keep) for o in owners):
        return "a resource with the lsn-socle tag"
    if any(n.startswith("lsnsocle-") for n in named) and not mine:
        return "a Name lsnsocle-..."
    if vpc_default is False and not mine:
        return "not the default VPC"
    return None


found = []
try:
    for reservation in call("ec2", "describe-instances", "Reservations"):
        instances = reservation.get("Instances")
        if not isinstance(instances, list) or not all(isinstance(i, dict) for i in instances):
            cannot("a reservation holds instances that are not a list.")
        for instance in instances:
            current = instance.get("State")
            if not isinstance(current, dict) or not isinstance(current.get("Name"), str):
                cannot("an instance has no state.")
            if current["Name"] == "terminated":
                continue
            label = judge(tags_of(instance))
            if label:
                found.append(("instance", label, state(current["Name"])))
    for address in call("ec2", "describe-addresses", "Addresses"):
        label = judge(tags_of(address))
        if label:
            found.append(("elastic-ip", label, "associated" if address.get("AssociationId") else "unassociated"))
    for vpc in call("ec2", "describe-vpcs", "Vpcs"):
        if not isinstance(vpc.get("IsDefault"), bool) or not isinstance(vpc.get("State"), str):
            cannot("a VPC has no IsDefault or no State.")
        vpc_tags = tags_of(vpc)
        label = judge(vpc_tags, vpc_default=vpc["IsDefault"])
        if not label and not vpc["IsDefault"] and keep:
            kept_vpcs.append(1)
        if label:
            found.append(("vpc", label, state(vpc["State"])))
    for nat in call("ec2", "describe-nat-gateways", "NatGateways"):
        if not isinstance(nat.get("State"), str):
            cannot("a NAT gateway has no State.")
        if nat["State"] == "deleted":
            continue
        label = judge(tags_of(nat))
        if label:
            found.append(("nat-gateway", label, state(nat["State"])))
    balancers = call("elbv2", "describe-load-balancers", "LoadBalancers")
    arns = [b.get("LoadBalancerArn") for b in balancers]
    if not all(isinstance(a, str) and re.fullmatch(r"arn:[A-Za-z0-9:/._-]{1,1000}", a) for a in arns) or len(set(arns)) != len(arns):
        cannot("a load balancer has no ARN, or two have the same.")
    described = {}
    for start in range(0, len(arns), 20):
        for description in call("elbv2", "describe-tags", "TagDescriptions", ["--resource-arns", *arns[start:start + 20]]):
            arn = description.get("ResourceArn")
            if arn not in arns or arn in described:
                cannot("the tags of a load balancer are described twice, or for a load balancer that was not asked.")
            described[arn] = tags_of(description)
    for balancer in balancers:
        if balancer["LoadBalancerArn"] not in described:
            cannot("a load balancer has no tags in the answer.")
        code = (balancer.get("State") or {}).get("Code") if isinstance(balancer.get("State"), dict) else None
        label = judge(described[balancer["LoadBalancerArn"]])
        if label:
            found.append(("load-balancer", label, state(code)))
    classic = call("elb", "describe-load-balancers", "LoadBalancerDescriptions")
    names = [b.get("LoadBalancerName") for b in classic]
    if not all(isinstance(n, str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9-]{0,31}", n) for n in names) or len(set(names)) != len(names):
        cannot("a classic load balancer has no name of the allowed form, or two have the same.")
    classic_described = {}
    for start in range(0, len(names), 20):
        for description in call("elb", "describe-tags", "TagDescriptions", ["--load-balancer-names", *names[start:start + 20]]):
            name = description.get("LoadBalancerName")
            if name not in names or name in classic_described:
                cannot("the tags of a classic load balancer are described twice, or for one that was not asked.")
            classic_described[name] = tags_of(description)
    for name in names:
        if name not in classic_described:
            cannot("a classic load balancer has no tags in the answer.")
        label = judge(classic_described[name])
        if label:
            found.append(("classic-load-balancer", label, "-"))
except SystemExit:
    raise
except Exception:  # an answer of a shape not foreseen: never a PASS
    cannot("an answer had a shape that the check does not know.")

if len(kept_ids) > 1:  # an earlier install of the same name is left (round 10, A2)
    found.append(("cluster", f"{len(kept_ids)} installs of the kept cluster: an earlier one is left", "-"))
if len(kept_vpcs) > 1:  # the same, seen by the VPCs of the kept cluster (one per install)
    found.append(("vpc", f"{len(kept_vpcs)} VPCs of the kept cluster: an earlier install is left", "-"))
shown = profile if not re.search(r"[0-9]{3,}", profile) else "<masked>"  # a profile named after an account number is not printed
where = f"region {region}, profile {shown}, kept: " + (f"cluster {keep}" if keep else "none")
if found:
    print(f"REFUSED ({where}): {len(found)} resource(s) of another cluster; the run must not start beside them:")
    for kind, label, current in found:
        print(f"  - {kind}: {label} ({current})")
    print("Destroy that cluster first (destroy-cluster, then teardown-check), or tell lsn-main why it stays.")
    sys.exit(1)
print(f"PASS ({where}): no instance, Elastic IP, NAT gateway, VPC or load balancer of another cluster, and no VPC but the default one.")
' "$AWS" "$REGION" "$AWS_PROFILE" "$KEEP" "$HOME" "$CLEAN_PATH"
