"""Runs every describe query of teardown_check_ec2_describe on a sample of the answer of its type (samples/<type>.json).

A query that does not return rows of [id, state] would make the role count every resource of that type as gone (an empty
answer means "gone"), so each query must return the ids of its sample, with a state, and a final state must be reachable.
Needs PyYAML and jmespath (requirements-dev.txt). Offline.
"""
import json
import os
import sys

import jmespath
import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULTS = os.path.join(HERE, '..', '..', 'roles', 'teardown_check', 'defaults', 'main.yml')
SAMPLES = os.path.join(HERE, 'samples')


def main():
    with open(DEFAULTS, encoding='utf-8') as handle:
        describe = yaml.safe_load(handle)['teardown_check_ec2_describe']
    samples = sorted(name[:-5] for name in os.listdir(SAMPLES) if name.endswith('.json'))
    errors = []
    if sorted(describe) != samples:
        errors.append(f'types of the map {sorted(describe)} differ from the samples {samples}')
    for kind, entry in sorted(describe.items()):
        if kind not in samples:
            continue
        for key in ('command', 'option', 'filter', 'query', 'extra', 'final'):
            if key not in entry:
                errors.append(f'{kind}: no {key}')
        if entry.get('option') not in ('--filter', '--filters'):
            errors.append(f"{kind}: the filter option is {entry.get('option')}, not --filter or --filters")
        with open(os.path.join(SAMPLES, f'{kind}.json'), encoding='utf-8') as handle:
            sample = json.load(handle)
        rows = jmespath.search(entry['query'], sample)
        if not isinstance(rows, list) or not rows:
            errors.append(f"{kind}: the query returns {rows!r} on its sample, it must return a list of [id, state] rows")
            continue
        for row in rows:
            if not (isinstance(row, list) and len(row) == 2 and all(isinstance(item, str) and item for item in row)):
                errors.append(f'{kind}: a row is {row!r}, expected [id, state]')
        ids = [row[0] for row in rows if isinstance(row, list) and row]
        if any(not item.startswith(prefix(kind)) for item in ids):
            errors.append(f'{kind}: ids {ids} do not look like a {kind} id')
        states = {row[1].lower() for row in rows if isinstance(row, list) and len(row) == 2}
        for final in entry.get('final', []):
            if final.lower() not in states and kind in ('instance', 'natgateway', 'vpc-endpoint'):
                errors.append(f'{kind}: the sample has no resource in the final state {final}, so the lowercase comparison is untested')
    for error in errors:
        print('FAIL', error, file=sys.stderr)
    print(f"{len(describe)} queries checked on their samples: {'FAILED' if errors else 'ok'}")
    return 1 if errors else 0


def prefix(kind):
    return {'instance': 'i-', 'natgateway': 'nat-', 'volume': 'vol-', 'network-interface': 'eni-', 'snapshot': 'snap-',
            'image': 'ami-', 'vpc-endpoint': 'vpce-', 'security-group': 'sg-', 'subnet': 'subnet-', 'vpc': 'vpc-',
            'internet-gateway': 'igw-', 'route-table': 'rtb-', 'elastic-ip': 'eipalloc-'}[kind]


if __name__ == '__main__':
    sys.exit(main())
