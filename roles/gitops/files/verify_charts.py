"""Pull and verify the Helm charts that Argo CD will install (ADR-0009, lsn-security R2).

Every helm-repository chart is signed (helm package --sign). Argo CD does not verify provenance, and a chart
uploaded again under the same version changes silently. This script pulls the chart of the root Application and
every chart its root renders, each with `helm pull --verify` against a keyring made of one key, the pinned one,
and refuses on any failure. It proves what is pinned at the time it runs; it does not prove a later re-sync.

The verified archives stay in <work dir>, named <chart>-<version>.tgz: a caller installs from those files, never
from a second download (a second pull would not be the verified one).

usage: verify_charts.py <key.asc> <fingerprint> <root application yaml> <work dir> [<chart>:<version> ...]
       verify_charts.py --judge <rendered.yaml> [<namespace of Argo CD>]   (the judgement of a rendering, no pull)
       verify_charts.py --health <argocd-health.yaml>   (the health checks that pass 2 would take from that file, no pull)
The extra charts (the chart of the two passes of the role) come from the repository of the root.
The root chart is chart suite (ROOT_CHART): the La Suite root left cluster-argocd on 2026-12-28, whose values-aoa-lasuite.yaml is now a tombstone.
The health checks of the Suite and the SuitePlatform are read from examples/argocd-health.yaml of the verified suite archive into
<work dir>/suite-health.json, for pass 2 of the role (no other download).
Prints a JSON list of {chart, version} on success; an error on stderr and exit 1 otherwise.
"""
import hashlib
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import time

import yaml


class Refused(Exception):
    """A chart or the key is not what the pin says."""


class StrictLoader(yaml.SafeLoader):
    """safe_load keeps the last of two equal keys, and another reader (Go yaml, kubectl) may keep another one: a key given twice is refused, at any depth
    (lsn-security, round 7). The same rule as scripts/normalise-run.py."""


def _construct_strict_mapping(loader, node, deep=False):
    # A merge key (<<) is expanded after this check and can add or override a key that was counted once: it is refused (lsn-security, round 8, nit).
    if any(key_node.tag == 'tag:yaml.org,2002:merge' for key_node, _node in node.value):
        raise Refused('the rendering has a merge key')
    seen = set()
    for key_node, _node in node.value:
        key = loader.construct_object(key_node, deep=True)
        try:
            if key in seen:
                raise Refused('the rendering has a key given twice')
            seen.add(key)
        except TypeError:  # a key that cannot be hashed: yaml refuses it below
            pass
    return yaml.SafeLoader.construct_mapping(loader, node, deep)


StrictLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _construct_strict_mapping)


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


# A chart name or a version is one path element of safe characters: it names a file in the work directory.
SAFE_ELEMENT = re.compile(r'[A-Za-z0-9][A-Za-z0-9._+-]*\Z')
HASH_LINE = re.compile(r'^Chart Hash Verified: sha256:([0-9a-f]{64})$', re.MULTILINE)


# helm pull meets transport errors in short bursts ("connection reset by peer" on the index or on the archive, measured from the lab host on
# 2026-12-28). A failed helm command (its exit status, whatever it says) is tried again, PULL_ATTEMPTS times at most in all, after PULL_BACKOFF
# seconds. Each attempt starts from a new empty directory and is judged on its own, so nothing of an attempt counts for another; a refusal of the
# checks below is never tried again.
PULL_ATTEMPTS = 3
PULL_BACKOFF = (2, 5)


class PullFailed(Exception):
    """The helm command of one attempt failed: the pull may be tried again."""


def pull_verified(chart, version, repo, keyring, fingerprint, work):
    """Pull one chart, trying a failed helm command again (PULL_ATTEMPTS), and return its verified archive in work."""
    if not SAFE_ELEMENT.match(chart) or not SAFE_ELEMENT.match(version):
        raise Refused(f'{chart[:60]!r} {version[:60]!r}: a chart and a version are names of safe characters')
    last = None
    for attempt in range(PULL_ATTEMPTS):
        if attempt:
            time.sleep(PULL_BACKOFF[attempt - 1])
        try:
            return pull_attempt(chart, version, repo, keyring, fingerprint, work)
        except PullFailed as error:
            last = error
    raise Refused(f'{chart} {version}: helm pull failed {PULL_ATTEMPTS} times, the last time: {last}')


def pull_attempt(chart, version, repo, keyring, fingerprint, work):
    """Pull one chart with --verify into a new directory of its own, and return its archive in work.

    helm saves the archive under the basename of the URL that the (unsigned) index gives, and keeps a file whose verification failed, so a file
    already in work proves nothing (lsn-main's review of bfbd2b7, M1): the pull goes to a new directory, which must then hold exactly
    <chart>-<version>.tgz and its .prov, the sha256 of that archive must be the hash that helm verified, and its Chart.yaml must name that chart and
    version. Only then do the two files move to work. The new directory, and only it, is removed at the end. A failed helm command raises
    PullFailed (pull_verified may try again); every other failure is a Refused.
    """
    name = f'{chart}-{version}.tgz'
    fresh = tempfile.mkdtemp(prefix='pull-', dir=work)
    try:
        out = run('helm', 'pull', chart, '--repo', repo, '--version', version, '--verify', '--keyring', keyring,
                  '--destination', fresh, check=False)
        if out.returncode != 0:
            raise PullFailed(f'helm pull {chart} failed: {(out.stderr or out.stdout).strip()[:400]}')
        said = out.stdout + out.stderr
        hashes = set(HASH_LINE.findall(said))
        if f'Using Key With Fingerprint: {fingerprint}' not in said or len(hashes) != 1:
            raise Refused(f'{chart} {version}: helm did not report a verification by {fingerprint} with one archive hash')
        saved = sorted(os.listdir(fresh))
        if saved != [name, name + '.prov']:
            raise Refused(f'{chart} {version}: helm saved {[entry[:60] for entry in saved[:4]]}, not {name} and its .prov')
        pulled = os.path.join(fresh, name)
        if not all(stat.S_ISREG(os.lstat(path).st_mode) for path in (pulled, pulled + '.prov')):
            raise Refused(f'{chart} {version}: what helm saved is not two regular files')
        with open(pulled, 'rb') as handle:
            digest = hashlib.sha256(handle.read()).hexdigest()
        if digest not in hashes:
            raise Refused(f'{chart} {version}: the archive saved is not the one whose hash helm verified')
        # The chart that the archive holds is the one asked for (lsn-security, on bfbd2b7): read before the archive moves, so that nothing that
        # fails here reaches work.
        try:
            with tarfile.open(pulled) as unpacked:
                member = unpacked.getmember(f'{chart}/Chart.yaml')
                if not member.isfile() or member.size > 65536:
                    raise Refused(f'{chart} {version}: {chart}/Chart.yaml of the archive is not a small regular file')
                meta = yaml.load(unpacked.extractfile(member), Loader=StrictLoader)
        except (KeyError, tarfile.TarError, yaml.YAMLError) as error:
            raise Refused(f'{chart} {version}: no readable {chart}/Chart.yaml in the archive ({type(error).__name__})') from error
        if not isinstance(meta, dict) or meta.get('name') != chart or meta.get('version') != version:
            raise Refused(f'{chart} {version}: the Chart.yaml of the archive names another chart or version')
        archive = os.path.join(work, name)
        os.replace(pulled + '.prov', archive + '.prov')
        os.replace(pulled, archive)
        return archive
    finally:
        shutil.rmtree(fresh, ignore_errors=True)


def flatten(docs, depth=0):
    """The objects of a rendering, a `kind: List` of apiVersion v1 unwrapped (two levels at most). Anything else that is not an object, and any other
    object that carries an `items` key, is refused: Kubernetes reads `items` as a list whatever the kind (lsn-security, round 5, MF9), so a judge that
    unwraps only the List would let an object hide others in it."""
    for doc in docs:
        if doc is None:
            continue
        if not isinstance(doc, dict) or not isinstance(doc.get('kind'), str):
            raise Refused('the root renders something that is not a Kubernetes object')
        if doc['kind'] == 'List' and doc.get('apiVersion') == 'v1':
            if depth >= 2:
                raise Refused('the root renders a List of Lists')
            items = doc.get('items', [])
            if not isinstance(items, list):
                raise Refused('the root renders a List whose items are not a list')
            yield from flatten(items, depth + 1)
        elif 'items' in doc:
            raise Refused(f"the root renders a {doc['kind'][:40]} that carries items: only a v1 List may")
        else:
            yield doc


# The only chart of the root (the role checks it too): cluster-argocd 21.3.513 and later render a tombstone for the La Suite root, and the root of
# earlier versions takes application.vars, which the role does not write any more.
ROOT_CHART = 'suite'

# The health checks that pass 2 takes from the verified suite archive: exactly one of each of these kinds of lasuite.startx.fr.
HEALTH_GROUP = 'lasuite.startx.fr'
HEALTH_KINDS = ('Suite', 'SuitePlatform')

# What an AppProject of the root may not carry: each of them lets an Application or a token act beyond the destinations that are judged.
PROJECT_FORBIDDEN = ('sourceNamespaces', 'destinationServiceAccounts')

# The one project role that the pinned chart renders in the AppProject `lasuite` (read in cluster-argocd 21.3.477, on 2026-12-16): all privileges on the
# applications of the project to the group system:cluster-admins, and to no other group. Chart suite 21.3.509 renders the same role, byte for byte. Any
# other role, or a change of this one, is refused, so that a new chart version that adds or widens a role is read before it is accepted (lsn-security,
# round 5 S2). The role of 21.3.474 also gave it to a group named admin, which an identity provider may populate: it is refused on purpose (round 6,
# MF15).
PROJECT_ROLES_ALLOWED = [{
    'description': 'All privileges to the group system:cluster-admins in the project',
    'groups': ['system:cluster-admins'],
    'name': 'admin',
    'policies': ['p, proj:lasuite:admin, *, *, */*, allow', 'g, system:cluster-admins, role:admin'],
}]


def judge_rendered(rendered, application_namespace='openshift-gitops'):
    """What the root renders must be Applications and AppProjects of argoproj.io/v1alpha1, nothing else (an ApplicationSet or a ConfigMap would reach no
    check), in the Argo CD namespace; an AppProject carries no sourceNamespaces, roles or destinationServiceAccounts; every Application must be a pinned
    Helm chart on the in-cluster server in an AppProject that the root renders (never `default`). The one project role of the pinned chart is accepted as it is.
    Returns (the sources of the children, the sorted namespaces of the children, the destinations of every AppProject)."""
    docs = list(flatten(yaml.load_all(rendered, Loader=StrictLoader)))
    for doc in docs:
        if doc['kind'] not in ('Application', 'AppProject'):
            raise Refused(f"the root renders a {doc['kind'][:40]}: only Application and AppProject are judged, so nothing else is accepted")
        if doc.get('apiVersion') != 'argoproj.io/v1alpha1':
            raise Refused(f"the root renders a {doc['kind']} of another apiVersion than argoproj.io/v1alpha1")
        metadata = doc.get('metadata')
        if not isinstance(metadata, dict) or not isinstance(metadata.get('name'), str) or not metadata['name']:
            raise Refused(f"the root renders a {doc['kind']} without a metadata.name")
        if metadata.get('namespace') not in (None, application_namespace):
            raise Refused(f"{metadata['name']}: it is not in the Argo CD namespace")
    projects = {doc['metadata']['name'] for doc in docs if doc['kind'] == 'AppProject'}
    project_destinations = []
    for doc in docs:
        if doc['kind'] == 'AppProject':
            spec = doc.get('spec', {})
            if not isinstance(spec, dict):
                raise Refused(f"{doc['metadata']['name']}: an AppProject whose spec is not a mapping")
            if any(key in spec for key in PROJECT_FORBIDDEN):
                raise Refused(f"{doc['metadata']['name']}: an AppProject of the root may not carry {', '.join(PROJECT_FORBIDDEN)}")
            if 'roles' in spec and not (doc['metadata']['name'] == 'lasuite' and spec['roles'] == PROJECT_ROLES_ALLOWED):
                raise Refused(f"{doc['metadata']['name']}: an AppProject of the root may carry no role, except the reviewed role of the project lasuite")
            destinations_of_project = spec.get('destinations', [])
            if not isinstance(destinations_of_project, list) or not all(isinstance(item, dict) for item in destinations_of_project):
                raise Refused(f"{doc['metadata']['name']}: AppProject destinations that are not a list of mappings")
            for destination in destinations_of_project:
                project_destinations.append({**{key: destination[key] for key in ('server', 'name', 'namespace') if key in destination},
                                             'project': doc['metadata']['name']})
    children = []
    destinations = set()
    for doc in docs:
        if doc['kind'] != 'Application':
            continue
        name = doc['metadata']['name']
        if not isinstance(doc.get('spec'), dict):
            raise Refused(f"{name}: an Application without a spec")
        project = doc['spec'].get('project')
        if not isinstance(project, str) or project == 'default' or project not in projects:
            raise Refused(f"{name}: its project is not an AppProject that the root renders (never default)")
        child = doc['spec'].get('source')
        if not child or 'chart' not in child or 'repoURL' not in child or 'targetRevision' not in child or 'sources' in doc['spec']:
            # `sources` (plural), a Git source with a path, or a missing field: not a pinned Helm chart, nothing to verify.
            raise Refused(f"{name}: not a single Helm chart with repoURL, chart and targetRevision")
        if not re.fullmatch(r'[0-9]+[.][0-9]+[.][0-9]+([-+][0-9A-Za-z.+-]*)?', str(child['targetRevision'])):
            raise Refused(f"{name}: unusable chart version {child['targetRevision']!r}")
        child_destination = doc['spec'].get('destination') or {}
        namespace = child_destination.get('namespace')
        if not isinstance(namespace, str) or not namespace:
            raise Refused(f"{name}: no destination namespace")
        if child_destination.get('server') != 'https://kubernetes.default.svc' or child_destination.get('name') not in (None, 'in-cluster'):
            raise Refused(f"{name}: a destination that is not the in-cluster server")
        destinations.add(namespace)
        children.append(child)
    return children, sorted(destinations), project_destinations


def main(key_file, fingerprint, root_file, work, *extra):
    os.makedirs(work, exist_ok=True)
    keyring = make_keyring(key_file, fingerprint, work)
    with open(root_file, encoding='utf-8') as handle:
        root = yaml.load(handle, Loader=StrictLoader)
    # The precondition of the chart (lsn-security, helm E1 v7): the root Application has one source, and its helm block holds
    # valueFiles and a valuesObject of root.vars only, no parameters. Anything else could rewrite the AppProject. Each level is a mapping, or the root
    # is refused (no traceback; lsn-security, R11 on bfbd2b7, B-N4).
    spec = root.get('spec') if isinstance(root, dict) else None
    source = spec.get('source') if isinstance(spec, dict) else None
    helm_block = source.get('helm') if isinstance(source, dict) else None
    values_object = helm_block.get('valuesObject') if isinstance(helm_block, dict) else None
    root_values = values_object.get('root') if isinstance(values_object, dict) else None
    if (not isinstance(root_values, dict)
            or 'sources' in spec
            or set(helm_block) - {'valueFiles', 'valuesObject'}
            or list(values_object) != ['root']
            or list(root_values) != ['vars']
            or not isinstance(root_values['vars'], dict)
            or not all(isinstance(key, str) and isinstance(value, str) for key, value in root_values['vars'].items())):
        raise Refused('the root Application must have one source, no helm parameters, and a valuesObject of root.vars only (strings)')
    value_files = helm_block.get('valueFiles', [])
    if not isinstance(value_files, list) or not all(isinstance(name, str) and SAFE_ELEMENT.match(name) for name in value_files):
        raise Refused('the valueFiles of the root are plain names of files of the chart')
    destination = spec.get('destination')
    if not isinstance(destination, dict) or root_values['vars'].get('argocdNamespace') != destination.get('namespace'):
        raise Refused('root.vars.argocdNamespace must be the namespace of the root Application')
    src = spec['source']
    if src.get('chart') != ROOT_CHART:
        raise Refused(f"the root chart must be {ROOT_CHART}: the La Suite root left cluster-argocd, whose values-aoa-lasuite.yaml is a tombstone")
    verified = []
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

    try:
        children, destinations, project_destinations = judge_rendered(rendered, root['spec']['destination']['namespace'])
    except (KeyError, TypeError, AttributeError, yaml.YAMLError) as error:
        raise Refused(f'a rendered object is not shaped as expected ({type(error).__name__})') from error
    for child in children:
        pull_verified(child['chart'], child['targetRevision'], child['repoURL'], keyring, fingerprint, work)
        entry = {'chart': child['chart'], 'version': child['targetRevision']}
        if entry not in verified:
            verified.append(entry)
    with open(os.path.join(work, 'child-destinations.json'), 'w', encoding='utf-8') as handle:
        json.dump(destinations, handle)
    with open(os.path.join(work, 'project-destinations.json'), 'w', encoding='utf-8') as handle:
        json.dump(project_destinations, handle)
    with open(os.path.join(work, 'suite-health.json'), 'w', encoding='utf-8') as handle:
        json.dump(suite_health(os.path.join(chart_dir, 'examples', 'argocd-health.yaml')), handle)
    print(json.dumps(verified))


def suite_health(path):
    """The health checks of HEALTH_KINDS in examples/argocd-health.yaml of the verified suite archive: an ArgoCD object whose
    spec.resourceHealthChecks holds exactly one check of each of these kinds of HEALTH_GROUP, each {group, kind, check} with a check that is
    a non-empty string. Anything else is refused: pass 2 would otherwise run without them and Argo CD would call a Suite Healthy too early."""
    if not os.path.isfile(path):
        raise Refused('the verified suite archive has no examples/argocd-health.yaml')
    with open(path, encoding='utf-8') as handle:
        try:
            doc = yaml.load(handle, Loader=StrictLoader)
        except yaml.YAMLError as error:
            raise Refused(f'examples/argocd-health.yaml is not YAML ({type(error).__name__})') from error
    spec = doc.get('spec') if isinstance(doc, dict) else None
    if (not isinstance(doc, dict) or doc.get('kind') != 'ArgoCD' or not str(doc.get('apiVersion', '')).startswith('argoproj.io/')
            or not isinstance(spec, dict)):
        raise Refused('examples/argocd-health.yaml is not an ArgoCD object of argoproj.io with a spec')
    checks = spec.get('resourceHealthChecks')
    if not isinstance(checks, list) or not all(isinstance(item, dict) for item in checks):
        raise Refused('examples/argocd-health.yaml has no list spec.resourceHealthChecks')
    found = [item for item in checks if item.get('group') == HEALTH_GROUP]
    if sorted(str(item.get('kind')) for item in found) != sorted(HEALTH_KINDS):
        raise Refused(f"examples/argocd-health.yaml must hold one health check of each of {', '.join(HEALTH_KINDS)} ({HEALTH_GROUP})")
    for item in found:
        if set(item) != {'group', 'kind', 'check'} or not isinstance(item['check'], str) or not item['check'].strip():
            raise Refused(f"examples/argocd-health.yaml: the health check of {item.get('kind')} is not a group, a kind and a check")
    return [{'group': item['group'], 'kind': item['kind'], 'check': item['check']} for item in sorted(found, key=lambda item: item['kind'])]


def judge_only(path, namespace='openshift-gitops'):
    """--judge <rendered.yaml> [<argo cd namespace>]: the judgement of a rendering without any pull (the tests use it). Prints a JSON object."""
    with open(path, encoding='utf-8') as handle:
        try:
            children, destinations, project_destinations = judge_rendered(handle.read(), namespace)
        except (KeyError, TypeError, AttributeError, yaml.YAMLError) as error:
            raise Refused(f'a rendered object is not shaped as expected ({type(error).__name__})') from error
    print(json.dumps({'children': len(children), 'destinations': destinations, 'project_destinations': project_destinations}))


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--health':
        try:
            print(json.dumps(suite_health(sys.argv[2])))
        except Refused as error:
            print(f'refused: {error}', file=sys.stderr)
            sys.exit(1)
        sys.exit(0)
    if len(sys.argv) in (3, 4) and sys.argv[1] == '--judge':
        try:
            judge_only(sys.argv[2], *sys.argv[3:])
        except Refused as error:
            print(f'refused: {error}', file=sys.stderr)
            sys.exit(1)
        sys.exit(0)
    if len(sys.argv) < 5 or sys.argv[1] in ('-h', '--help'):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    try:
        main(*sys.argv[1:])
    except Refused as error:
        print(f'refused: {error}', file=sys.stderr)
        sys.exit(1)
