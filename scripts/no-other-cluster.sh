#!/bin/sh
# First step of a cluster run: no other cluster may exist in the region (user condition of 2026-12-19). A person runs it, with the AWS profile of the lab: it
# only READS (describe-* calls of EC2, ELBv2 and ELB), it creates, changes and deletes nothing, and no agent runs it (ADR-0004).
#
# What counts as another cluster (exit 1): any instance, Elastic IP, NAT gateway, VPC or load balancer that carries a tag key kubernetes.io/cluster/<id> (any
# OpenShift or Kubernetes cluster), the tag key lsn-socle (what this repository creates), or a Name that starts with lsnsocle-; and any VPC that is not the
# default VPC of the region. The only exception is the cluster named by --keep-cluster, matched by its exact name: its resources carry
# kubernetes.io/cluster/<name>-<5 characters> or lsn-socle=<name>, and nothing else is spared (a cluster named <name>-b counts). Without --keep-cluster, every
# cluster counts. A resource without those tags (a reserved Elastic IP, an instance outside a cluster) is not a cluster and is not counted.
#
# It fails closed (exit 2, nothing judged): no AWS_PROFILE, an answer that is not the expected JSON, a truncated answer (NextToken or NextMarker), a failed call,
# any error. aws runs with an empty environment (HOME, PATH and LC_ALL=C only) and with --profile and --region: an AWS_ENDPOINT_URL, AWS_REGION or credential
# variable of the shell is not used, and credentials or an endpoint set in the shell are refused (AWS_CONFIG_FILE and AWS_SHARED_CREDENTIALS_FILE, the files
# of the profile, are passed on). The output never holds a Name tag: a resource is named by
# its cluster key with the last segment (the installer suffix) masked, in [a-z0-9-], with numbers of 3 digits or more, addresses and identifiers masked.
#
# usage: AWS_PROFILE=<profile> sh scripts/no-other-cluster.sh [--keep-cluster <name>] [region]     (default region: eu-north-1)
#        sh scripts/no-other-cluster.sh --dry-run [--keep-cluster <name>] [region]               (prints the calls, runs none)
#        sh scripts/no-other-cluster.sh --help
# exit: 0 no other cluster, 1 at least one (the run must not start), 2 the check could not judge.
set -eu
umask 077

fail() { echo "no-other-cluster: $*" >&2; exit 2; }
matches() { printf '%s\n' "$1" | LC_ALL=C grep -Eq "$2"; }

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
[ -z "$KEEP" ] || matches "$KEEP" '^[a-z][a-z0-9-]{0,30}[a-z0-9]$' || fail "the cluster to keep is not a cluster name ([a-z0-9-])"

CALLS='ec2 describe-instances|ec2 describe-addresses|ec2 describe-vpcs|ec2 describe-nat-gateways|elbv2 describe-load-balancers|elbv2 describe-tags|elb describe-load-balancers|elb describe-tags'
if [ -n "$DRY" ]; then
  echo "dry run: nothing is called. A real run reads, in $REGION, with --profile <AWS_PROFILE> and an empty environment:"
  printf '%s\n' "$CALLS" | tr '|' '\n' | sed 's/^/  aws --profile <profile> --region '"$REGION"' --output json /; s/describe-tags$/describe-tags (the load balancers found, 20 at a time)/'
  echo "and keeps: ${KEEP:-no cluster (every cluster counts)}"
  exit 0
fi
[ -n "${AWS_PROFILE:-}" ] || fail "AWS_PROFILE is required: the check reads one named profile, never the variables of the shell"
# credentials or an endpoint in the shell would be another account or another API than the profile says: refused, not only left out (round 10)
for name in AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_ENDPOINT_URL AWS_ENDPOINT_URL_EC2 AWS_ENDPOINT_URL_ELASTIC_LOAD_BALANCING \
            AWS_ENDPOINT_URL_ELASTIC_LOAD_BALANCING_V2 AWS_CA_BUNDLE; do
  eval "[ -z \"\${$name:-}\" ]" || fail "$name is set in the shell: unset it, the check reads the profile $AWS_PROFILE of your AWS files only"
done
matches "$AWS_PROFILE" '^[A-Za-z0-9._@-]{1,100}$' || fail "AWS_PROFILE has a character that is not allowed"
case "${HOME:-}" in /*) ;; *) fail "HOME is not an absolute path" ;; esac
# the AWS files that hold the profile (the lab ones, ADR-0006), when the shell names them: absolute paths to existing files, passed on
FILES=
for name in AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE; do
  eval "value=\${$name:-}"
  [ -n "$value" ] || continue
  matches "$value" '^/[A-Za-z0-9._/-]{1,300}$' && [ -f "$value" ] || fail "$name is not the absolute path of a file"
  FILES="$FILES $name=$value"
done
AWS=$(command -v aws) || fail "the aws command is not found"
case "$AWS" in /*) ;; *) fail "the aws command is not a file" ;; esac
PY=$(command -v python3 || command -v python) || fail "python3 is not found (it reads the answers of aws)"
# the PATH of aws itself (a pip install of aws v1 needs python on it): the absolute entries of the caller's, one line
CLEAN_PATH=$(printf '%s' "$PATH" | tr ':' '\n' | LC_ALL=C grep -E '^/[A-Za-z0-9._/+-]*$' | tr '\n' ':' | sed 's/:$//')

# shellcheck disable=SC2086 # FILES holds NAME=/path words without blanks (validated above)
exec env -i HOME="$HOME" PATH="$CLEAN_PATH" LC_ALL=C $FILES "$PY" -I -c '
import json, re, subprocess, sys

aws, region, profile, keep = sys.argv[1:5]
ENV = {"HOME": sys.argv[5], "PATH": sys.argv[6], "LC_ALL": "C"}
ENV.update({k: v for k, v in __import__("os").environ.items() if k in ("AWS_CONFIG_FILE", "AWS_SHARED_CREDENTIALS_FILE")})


def cannot(text):
    print("no-other-cluster: " + text + " Nothing was judged.", file=sys.stderr)
    sys.exit(2)


def call(service, command, key, extra=()):
    argv = [aws, "--profile", profile, "--region", region, "--output", "json", service, command, *extra]
    try:
        done = subprocess.run(argv, env=ENV, capture_output=True, timeout=300, check=False)
    except (OSError, subprocess.TimeoutExpired):
        cannot(f"aws {service} {command} did not run.")
    if done.returncode != 0:
        cannot(f"aws {service} {command} failed: no profile, no right to read, or no network.")
    try:
        answer = json.loads(done.stdout)
    except ValueError:
        cannot(f"aws {service} {command} did not answer JSON.")
    if not isinstance(answer, dict) or not isinstance(answer.get(key), list):
        cannot(f"aws {service} {command} did not answer a list {key}.")
    if "NextToken" in answer or "NextMarker" in answer:
        cannot(f"aws {service} {command} answered one page only.")
    for item in answer[key]:
        if not isinstance(item, dict):
            cannot(f"aws {service} {command} answered an item that is not an object.")
    return answer[key]


def tagmap(item):
    tags = item.get("Tags", item.get("TagSet", []))
    if tags is None:
        tags = []
    if not isinstance(tags, list) or not all(isinstance(t, dict) and isinstance(t.get("Key"), str) for t in tags):
        cannot("a resource has tags that are not a list of keys.")
    return {t["Key"]: t.get("Value") if isinstance(t.get("Value"), str) else "" for t in tags}


def safe(text):
    text = re.sub(r"[0-9]{1,3}(?:[.][0-9]{1,3}){3}", "\0ip\0", str(text).lower())
    text = re.sub(r"[^a-z0-9\0-]", "_", text)
    text = re.sub(r"[0-9a-f]{8,}", "<id>", text)
    text = re.sub(r"[0-9]{3,}", "<n>", text)
    return text.replace("\0ip\0", "<ip>")[:60] or "-"


def cluster_label(cluster_id):
    # the last segment is the random suffix of the installer, whatever its length: masked by position
    head = cluster_id.rsplit("-", 1)[0] if "-" in cluster_id else ""
    return "cluster " + (safe(head) + "-<xxxxx>" if head else "<xxxxx>")


def kept(cluster_id):
    return bool(keep) and (cluster_id == keep or re.fullmatch(re.escape(keep) + r"-[a-z0-9]{5}", cluster_id) is not None)


def judge(tags, vpc_default=None):
    """None when the resource is not another cluster, else a label."""
    ids = [k[len("kubernetes.io/cluster/"):] for k in tags if k.startswith("kubernetes.io/cluster/")]
    owner = tags.get("lsn-socle")
    name = tags.get("Name", "")
    mine = [i for i in ids if kept(i)] + ([owner] if owner is not None and keep and owner == keep else [])
    other = [i for i in ids if not kept(i)]
    # a Name tag is never printed (round 10, N7: a free-text Name holds suffixes, addresses, anything): the label comes from a cluster key, preferably one of
    # this repository, or from the lsn-socle tag
    if other:
        return cluster_label(sorted(other, key=lambda i: not i.startswith("lsnsocle-"))[0])
    if owner is not None and not (keep and owner == keep):
        return "lsn-socle " + safe(owner)
    if name.startswith("lsnsocle-") and not mine:
        return "a Name lsnsocle-..."
    if vpc_default is False and not mine:
        return "not the default VPC"
    return None


found = []
try:
    for reservation in call("ec2", "describe-instances", "Reservations"):
        instances = reservation.get("Instances", [])
        if not isinstance(instances, list) or not all(isinstance(i, dict) for i in instances):
            cannot("a reservation holds instances that are not a list.")
        for instance in instances:
            state = (instance.get("State") or {}).get("Name", "?")
            if state in ("terminated", "shutting-down"):
                continue
            label = judge(tagmap(instance))
            if label:
                found.append(("instance", label, safe(state)))
    for address in call("ec2", "describe-addresses", "Addresses"):
        label = judge(tagmap(address))
        if label:
            found.append(("elastic-ip", label, "associated" if address.get("AssociationId") else "unassociated"))
    for vpc in call("ec2", "describe-vpcs", "Vpcs"):
        label = judge(tagmap(vpc), vpc_default=vpc.get("IsDefault") is True)
        if label:
            found.append(("vpc", label, safe(vpc.get("State", "?"))))
    for nat in call("ec2", "describe-nat-gateways", "NatGateways"):
        if nat.get("State") in ("deleted", "deleting", "failed"):
            continue
        label = judge(tagmap(nat))
        if label:
            found.append(("nat-gateway", label, safe(nat.get("State", "?"))))
    balancers = call("elbv2", "describe-load-balancers", "LoadBalancers")
    arns = [b.get("LoadBalancerArn") for b in balancers]
    if not all(isinstance(a, str) and a for a in arns):
        cannot("a load balancer has no ARN.")
    tags_of = {}
    for start in range(0, len(arns), 20):
        for description in call("elbv2", "describe-tags", "TagDescriptions", ["--resource-arns", *arns[start:start + 20]]):
            tags_of[description.get("ResourceArn")] = tagmap(description)
    for balancer in balancers:
        if balancer["LoadBalancerArn"] not in tags_of:
            cannot("a load balancer has no tags in the answer.")
        tags = dict(tags_of[balancer["LoadBalancerArn"]])
        tags.setdefault("Name", str(balancer.get("LoadBalancerName", "")))
        label = judge(tags)
        if label:
            found.append(("load-balancer", label, safe((balancer.get("State") or {}).get("Code", "?"))))
    classic = call("elb", "describe-load-balancers", "LoadBalancerDescriptions")
    names = [b.get("LoadBalancerName") for b in classic]
    if not all(isinstance(n, str) and n for n in names):
        cannot("a classic load balancer has no name.")
    classic_tags = {}
    for start in range(0, len(names), 20):
        for description in call("elb", "describe-tags", "TagDescriptions", ["--load-balancer-names", *names[start:start + 20]]):
            classic_tags[description.get("LoadBalancerName")] = tagmap(description)
    for name in names:
        if name not in classic_tags:
            cannot("a classic load balancer has no tags in the answer.")
        tags = dict(classic_tags[name])
        tags.setdefault("Name", name)
        label = judge(tags)
        if label:
            found.append(("classic-load-balancer", label, "-"))
except SystemExit:
    raise
except Exception:  # an answer of a shape not foreseen: never a PASS
    cannot("an answer had a shape that the check does not know.")

where = f"region {region}, profile {safe(profile)}, kept: " + (f"cluster {safe(keep)}" if keep else "none")
if found:
    print(f"REFUSED ({where}): {len(found)} resource(s) of another cluster; the run must not start beside them:")
    for kind, label, state in found:
        print(f"  - {kind}: {label} ({state})")
    print("Destroy that cluster first (destroy-cluster, then teardown-check), or tell lsn-main why it stays.")
    sys.exit(1)
print(f"PASS ({where}): no instance, Elastic IP, NAT gateway, VPC or load balancer of another cluster, and no VPC but the default one.")
' "$AWS" "$REGION" "$AWS_PROFILE" "$KEEP" "$HOME" "$CLEAN_PATH"
