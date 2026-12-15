"""Pull and verify the Helm charts that Argo CD will install (ADR-0009, lsn-security R2).

Every helm-repository chart is signed (helm package --sign). Argo CD does not verify provenance, and a chart
uploaded again under the same version changes silently. This script pulls the chart of the root Application and
every chart its root renders, each with `helm pull --verify` against a keyring made of one key, the pinned one,
and refuses on any failure. It proves what is pinned at the time it runs; it does not prove a later re-sync.

The verified archives stay in <work dir>, named <chart>-<version>.tgz: a caller installs from those files, never
from a second download (a second pull would not be the verified one).

usage: verify_charts.py <key.asc> <fingerprint> <root application yaml> <work dir> [<chart>:<version> ...]
The extra charts (the chart of the two passes of the role) come from the repository of the root.
Prints a JSON list of {chart, version} on success; an error on stderr and exit 1 otherwise.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile

import yaml


class Refused(Exception):
    """A chart or the key is not what the pin says."""


def run(*args, check=True):
    result = subprocess.run(args, capture_output=True, text=True, check=False)
    if check and result.returncode != 0:
        raise Refused(f"{' '.join(args[:3])} failed: {(result.stderr or result.stdout).strip()[:400]}")
    return result


def make_keyring(key_file, fingerprint, work):
    """The keyring holds exactly one key, and it is the pinned one."""
    lines = run('gpg', '--batch', '--show-keys', '--with-colons', key_file).stdout.splitlines()
    primaries = [line for line in lines if line.startswith('pub:')]
    fingerprints = [line.split(':')[9] for line in lines if line.startswith('fpr:')]
    # The first fpr line follows the pub line: it is the fingerprint of the primary key.
    if len(primaries) != 1 or not fingerprints or fingerprints[0] != fingerprint:
        raise Refused(f'the key file {key_file} is not the single key {fingerprint}: refusing every chart')
    keyring = os.path.join(work, 'keyring.gpg')
    with open(key_file, 'rb') as source:
        armored = source.read()
    dearmored = subprocess.run(['gpg', '--batch', '--dearmor'], input=armored, capture_output=True, check=True).stdout
    with open(keyring, 'wb') as handle:
        handle.write(dearmored)
    return keyring


def pull_verified(chart, version, repo, keyring, fingerprint, work):
    out = run('helm', 'pull', chart, '--repo', repo, '--version', version, '--verify', '--keyring', keyring,
              '--destination', work)
    said = out.stdout + out.stderr
    if f'Using Key With Fingerprint: {fingerprint}' not in said or 'Chart Hash Verified' not in said:
        raise Refused(f'{chart} {version}: helm did not report a verification by {fingerprint}')
    archive = os.path.join(work, f'{chart}-{version}.tgz')
    if not os.path.exists(archive) or not os.path.exists(archive + '.prov'):
        raise Refused(f'{chart} {version}: no archive with its .prov in {work}')
    return archive


def main(key_file, fingerprint, root_file, work, *extra):
    os.makedirs(work, exist_ok=True)
    keyring = make_keyring(key_file, fingerprint, work)
    with open(root_file, encoding='utf-8') as handle:
        root = yaml.safe_load(handle)
    # The precondition of the chart (lsn-security, helm E1 v7): the root Application has one source, and its helm block holds
    # valueFiles and a valuesObject of application.vars only, no parameters. Anything else could rewrite the AppProject.
    spec = root['spec']
    helm_block = (spec.get('source') or {}).get('helm') or {}
    values_object = helm_block.get('valuesObject') or {}
    application = values_object.get('application')
    if ('sources' in spec or set(helm_block) - {'valueFiles', 'valuesObject'} or list(values_object) != ['application']
            or not isinstance(application, dict) or list(application) != ['vars'] or not isinstance(application['vars'], dict)
            or not all(isinstance(key, str) and isinstance(value, str) for key, value in application['vars'].items())):
        raise Refused('the root Application must have one source, no helm parameters, and a valuesObject of application.vars only (strings)')
    src = spec['source']
    verified = []
    destinations = set()  # the namespace of every child Application of the root: apply.yml checks that each is covered
    project_destinations = []  # the destinations of every AppProject that the root renders: the same

    root_archive = pull_verified(src['chart'], src['targetRevision'], src['repoURL'], keyring, fingerprint, work)
    verified.append({'chart': src['chart'], 'version': src['targetRevision']})

    for spec in extra:
        chart, separator, version = spec.partition(':')
        if not chart or not separator or not version:
            raise Refused(f'an extra chart is <chart>:<version>, not {spec!r}')
        pull_verified(chart, version, src['repoURL'], keyring, fingerprint, work)
        entry = {'chart': chart, 'version': version}
        if entry not in verified:
            verified.append(entry)

    # The root chart, unpacked next to its archive, renders the child Applications with the root's own values.
    unpacked = os.path.join(work, 'root-chart')
    shutil.rmtree(unpacked, ignore_errors=True)  # nothing of an earlier run stays next to what is rendered
    os.makedirs(unpacked, exist_ok=True)
    with tarfile.open(root_archive) as archive:
        archive.extractall(unpacked, filter='data')
    chart_dir = os.path.join(unpacked, src['chart'])
    values = os.path.join(work, 'root-values.yaml')
    with open(values, 'w', encoding='utf-8') as handle:
        yaml.safe_dump((src.get('helm') or {}).get('valuesObject') or {}, handle)
    files = [os.path.join(chart_dir, name) for name in (src.get('helm') or {}).get('valueFiles', [])]
    rendered = run('helm', 'template', root['metadata']['name'], chart_dir, '--namespace',
                   root['spec']['destination']['namespace'],
                   *[arg for name in files + [values] for arg in ('--values', name)]).stdout

    for doc in yaml.safe_load_all(rendered):
        if doc and doc.get('kind') == 'AppProject':
            for destination in (doc.get('spec') or {}).get('destinations') or []:
                project_destinations.append({key: destination[key] for key in ('server', 'name', 'namespace') if key in destination})
            continue
        if not doc or doc.get('kind') != 'Application':
            continue
        child = doc['spec'].get('source')
        if not child or 'chart' not in child or 'repoURL' not in child or 'targetRevision' not in child:
            # `sources` (plural), a Git source with a path, or a missing field: not a pinned Helm chart, nothing to verify.
            raise Refused(f"{doc['metadata']['name']}: not a single Helm chart with repoURL, chart and targetRevision")
        if not re.fullmatch(r'[0-9]+[.][0-9]+[.][0-9]+([-+][0-9A-Za-z.+-]*)?', str(child['targetRevision'])):
            raise Refused(f"{doc['metadata']['name']}: unusable chart version {child['targetRevision']!r}")
        child_destination = doc['spec'].get('destination') or {}
        destination = child_destination.get('namespace')
        if not isinstance(destination, str) or not destination:
            raise Refused(f"{doc['metadata']['name']}: no destination namespace")
        if child_destination.get('server') != 'https://kubernetes.default.svc' or child_destination.get('name') not in (None, 'in-cluster'):
            raise Refused(f"{doc['metadata']['name']}: a destination that is not the in-cluster server")
        destinations.add(destination)
        pull_verified(child['chart'], child['targetRevision'], child['repoURL'], keyring, fingerprint, work)
        entry = {'chart': child['chart'], 'version': child['targetRevision']}
        if entry not in verified:
            verified.append(entry)
    with open(os.path.join(work, 'child-destinations.json'), 'w', encoding='utf-8') as handle:
        json.dump(sorted(destinations), handle)
    with open(os.path.join(work, 'project-destinations.json'), 'w', encoding='utf-8') as handle:
        json.dump(project_destinations, handle)
    print(json.dumps(verified))


if __name__ == '__main__':
    if len(sys.argv) < 5 or sys.argv[1] in ('-h', '--help'):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    try:
        main(*sys.argv[1:])
    except Refused as error:
        print(f'refused: {error}', file=sys.stderr)
        sys.exit(1)
