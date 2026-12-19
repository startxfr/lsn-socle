#!/bin/sh
# First step of a cluster run: no other cluster of this repository may exist in the region (user condition of 2026-12-19). A person runs it, with the AWS profile
# of the lab: it only READS (describe-* calls of EC2 and ELBv2), it creates, changes and deletes nothing, and no agent runs it (ADR-0004).
#
# It lists the resources that belong to a cluster named lsnsocle-* (the clusters of this repository: instances, load balancers, Elastic IPs, VPCs and NAT gateways;
# a resource counts when its Name tag, its load balancer name, or a tag key `kubernetes.io/cluster/<name>` starts with `lsnsocle-`) and refuses to go on (exit 1)
# when there is one. The lab SNO `lsnsno-*` and the other resources of the account are not counted. The output holds names with the random suffix of the
# installer masked, never an identifier, an account number or an address.
#
# usage: AWS_PROFILE=<profile> sh scripts/no-other-cluster.sh [region]      (default region: eu-north-1)
#        sh scripts/no-other-cluster.sh --dry-run [region]                   (prints the calls, runs none)
#        sh scripts/no-other-cluster.sh --help
# exit: 0 no such resource, 1 at least one (the run must not start), 2 the check could not run.
set -eu

fail() { echo "no-other-cluster: $*" >&2; exit 2; }

DRY=
case "${1:-}" in
  --help|-h) sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
  --dry-run) DRY=1; shift ;;
esac
REGION=${1:-eu-north-1}
printf '%s\n' "$REGION" | grep -Eq '^[a-z]{2}-[a-z]+-[0-9]$' || fail "the region is not a region name"
if [ -n "${AWS_PROFILE:-}" ]; then
  printf '%s\n' "$AWS_PROFILE" | grep -Eq '^[A-Za-z0-9._@-]{1,100}$' || fail "AWS_PROFILE has a character that is not allowed"
fi

CALLS='ec2 describe-instances|ec2 describe-addresses|ec2 describe-vpcs|ec2 describe-nat-gateways|elbv2 describe-load-balancers'
if [ -n "$DRY" ]; then
  echo "dry run: nothing is called. A real run reads, in $REGION:"
  printf '%s\n' "$CALLS" | tr '|' '\n' | sed 's/^/  aws /; s/$/ --output json/'
  exit 0
fi
command -v aws >/dev/null 2>&1 || fail "the aws command is not found"
PY=$(command -v python3 || command -v python) || fail "python3 is not found (it reads the answers of aws)"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
for call in $(printf '%s\n' "$CALLS" | tr ' |' '_\n'); do
  service=${call%%_*}; command=${call#*_}
  # --max-items would cut a list: the pages are read whole
  aws "$service" "$command" --region "$REGION" --output json > "$TMP/$service-$command.json" 2>/dev/null \
    || fail "aws $service $command failed: no profile, no right to read, or no network. Nothing was judged."
done

"$PY" - "$TMP" <<'PY'
import json, re, sys
tmp = sys.argv[1]
PREFIX = 'lsnsocle-'
found = []


def load(name):
    with open(f'{tmp}/{name}.json', encoding='utf-8') as handle:
        return json.load(handle)


def tags(item):
    return {t.get('Key', ''): t.get('Value', '') for t in item.get('Tags') or item.get('TagSet') or []}


def counts(tagmap):
    return tagmap.get('Name', '').startswith(PREFIX) or any(key.startswith('kubernetes.io/cluster/' + PREFIX) for key in tagmap)


def mask(text):
    text = re.sub(r'(lsnsocle-[a-z0-9]+)-[a-z0-9]{5}\b', r'\1-<xxxxx>', text)
    return re.sub(r'[0-9]{12}', '<acct>', text)[:80]


def label(tagmap):
    name = tagmap.get('Name') or next((k.rsplit('/', 1)[1] for k in tagmap if k.startswith('kubernetes.io/cluster/')), '-')
    return mask(name)


for reservation in load('ec2-describe-instances').get('Reservations', []):
    for instance in reservation.get('Instances', []):
        if instance.get('State', {}).get('Name') in ('terminated', 'shutting-down'):
            continue
        if counts(tags(instance)):
            found.append(('instance', label(tags(instance)), instance.get('State', {}).get('Name', '?')))
for address in load('ec2-describe-addresses').get('Addresses', []):
    if counts(tags(address)):
        found.append(('elastic-ip', label(tags(address)), 'associated' if address.get('AssociationId') else 'unassociated'))
for vpc in load('ec2-describe-vpcs').get('Vpcs', []):
    if counts(tags(vpc)):
        found.append(('vpc', label(tags(vpc)), vpc.get('State', '?')))
for nat in load('ec2-describe-nat-gateways').get('NatGateways', []):
    if nat.get('State') not in ('deleted', 'deleting', 'failed') and counts(tags(nat)):
        found.append(('nat-gateway', label(tags(nat)), nat.get('State', '?')))
for balancer in load('elbv2-describe-load-balancers').get('LoadBalancers', []):
    if balancer.get('LoadBalancerName', '').startswith(PREFIX):
        found.append(('load-balancer', mask(balancer['LoadBalancerName']), balancer.get('State', {}).get('Code', '?')))

if found:
    print(f'REFUSED: {len(found)} resource(s) of a cluster lsnsocle-* exist; a second cluster must not run beside them:')
    for kind, name, state in found:
        print(f'  - {kind}: {name} ({state})')
    print('Destroy that cluster first (destroy-cluster, then teardown-check), or tell lsn-main why it stays.')
    sys.exit(1)
print('PASS: no instance, load balancer, Elastic IP, VPC or NAT gateway of a cluster lsnsocle-* in the region (the lab SNO lsnsno-* is not counted).')
PY
