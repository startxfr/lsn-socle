"""Coverage of the Argo CD rights (ADR-0009), for make test-gitops-chart.

Renders every child Application of the rendered root (pulls each child chart, public, read-only) and
checks that Argo CD may write each object it renders: by the default ClusterRole of OpenShift GitOps,
by the rights of the role gitops, or in a namespace that a rendered Namespace labels
argocd.argoproj.io/managed-by=<the Argo CD namespace>. Prints JSON: the objects nobody covers.

usage: coverage.py <root render (multi-document YAML)> <work dir> <rights JSON>
"""
import json
import os
import re
import subprocess
import sys

import yaml

# Writes of the application controller ClusterRole of OpenShift GitOps 1.22.6, read on a cluster on
# 2026-12-11 (reads are granted on everything). group -> resources, '*' for all of the group.
DEFAULT_WRITES = {
    'operators.coreos.com': {'*'}, 'operator.openshift.io': {'*'}, 'user.openshift.io': {'*'},
    'config.openshift.io': {'*'}, 'console.openshift.io': {'*'}, 'rbac.authorization.k8s.io': {'*'},
    'storage.k8s.io': {'*'}, 'machine.openshift.io': {'*'}, 'machineconfiguration.openshift.io': {'*'},
    '': {'namespaces', 'persistentvolumeclaims', 'persistentvolumes', 'configmaps'},
    'compliance.openshift.io': {'scansettingbindings'},
}
# The scope of each kind the charts may render without a namespace. A kind in neither set fails the
# test: add it to the right one.
CLUSTER_KINDS = {
    'Namespace', 'CustomResourceDefinition', 'ValidatingWebhookConfiguration', 'MutatingWebhookConfiguration',
    'ClusterRole', 'ClusterRoleBinding', 'SecurityContextConstraints', 'SuitePlatform', 'PersistentVolume',
    'StorageClass', 'ConsolePlugin', 'ConsoleLink', 'ClusterIssuer', 'APIService', 'PriorityClass',
}
NAMESPACED_KINDS = {
    'ConfigMap', 'Secret', 'Service', 'ServiceAccount', 'Deployment', 'StatefulSet', 'DaemonSet', 'Job', 'CronJob',
    'Role', 'RoleBinding', 'Certificate', 'Issuer', 'Suite', 'Tuned', 'CatalogSource', 'OperatorGroup',
    'Subscription', 'PersistentVolumeClaim', 'Route', 'NetworkPolicy', 'PodDisruptionBudget', 'ServiceMonitor',
}


def resource(kind):
    k = kind.lower()
    if k.endswith('s'):
        return k
    return k[:-1] + 'ies' if k.endswith('y') else k + 's'


def helm(*args):
    return subprocess.run(['helm', *args], check=True, capture_output=True, text=True).stdout


def refuse(message):
    print(json.dumps({'error': message}))
    sys.exit(2)


def shape_refused(app, name):
    """The one source of a child Application, as Argo CD gives its values to helm: chart suite (21.3.509) writes helm.valuesObject
    (a mapping), older roots helm.values (a string), never both and no other helm key. Any other shape stops the test (exit 2) before
    any pull, so a child is never rendered with values the test did not read."""
    spec = app.get('spec')
    if not isinstance(name, str) or not re.fullmatch(r'[a-z0-9]([a-z0-9-]*[a-z0-9])?', name) or not isinstance(spec, dict):
        refuse(f'a child Application without a name or a spec: {name!r}')
    if 'sources' in spec or not isinstance(spec.get('source'), dict):
        refuse(f'the child {name} must have one spec.source and no spec.sources')
    source_helm = spec['source'].get('helm')
    if source_helm is None:
        return spec['source']
    if not isinstance(source_helm, dict):
        refuse(f'helm of the child {name} is not a mapping')
    if not set(source_helm) <= {'values', 'valuesObject'}:
        refuse(f'helm of the child {name} carries other keys: {sorted(set(source_helm) - {"values", "valuesObject"})}')
    if 'values' in source_helm and 'valuesObject' in source_helm:
        refuse(f'both values and valuesObject in the child {name}')
    if 'valuesObject' in source_helm and not isinstance(source_helm['valuesObject'], dict):
        refuse(f'valuesObject of the child {name} is not a mapping')
    if 'values' in source_helm and not isinstance(source_helm['values'], str):
        refuse(f'values of the child {name} is not a string')
    return spec['source']


def main(root_file, work, rights_file):
    with open(rights_file, encoding='utf-8') as handle:
        rights = json.load(handle)
    argocd_ns = rights['argocd_namespace']
    cluster = {(r['group'], res) for r in rights['cluster'] for res in r['resources']}
    namespaced = {(r['namespace'], r['group'], res) for r in rights['namespaced'] for res in r['resources']}

    objects = []  # {group, kind, namespace (None: cluster-scoped), doc}
    destinations = set()  # the namespace of every child Application and of every namespaced object it renders
    per_child = {}  # the number of objects each child Application renders
    with open(root_file, encoding='utf-8') as handle:
        root_docs = list(yaml.safe_load_all(handle))
    for app in root_docs:
        if not app or app.get('kind') != 'Application':
            continue
        name = app.get('metadata', {}).get('name')
        src = shape_refused(app, name)
        if name in per_child:
            refuse(f'two child Applications named {name}')
        per_child[name] = 0
        dest = app['spec']['destination']['namespace']
        destinations.add(dest)
        source_helm = src.get('helm') or {}
        values_text = yaml.safe_dump(source_helm['valuesObject']) if 'valuesObject' in source_helm else source_helm.get('values', '')
        tgz = os.path.join(work, f"{src['chart']}-{src['targetRevision']}.tgz")
        if not os.path.exists(tgz):
            helm('pull', src['chart'], '--version', src['targetRevision'], '--repo', src['repoURL'], '-d', work)
        values = os.path.join(work, name + '.values.yaml')
        with open(values, 'w') as f:
            f.write(values_text)
        for doc in yaml.safe_load_all(helm('template', name, tgz, '-n', dest, '-f', values)):
            if not doc:
                continue
            group = doc['apiVersion'].rpartition('/')[0]
            ns = doc.get('metadata', {}).get('namespace')
            kind = doc['kind']
            if ns is None and kind not in CLUSTER_KINDS:
                if kind not in NAMESPACED_KINDS:
                    refuse(f'unknown scope of {group}/{kind} in {name}')
                ns = dest
            if kind in CLUSTER_KINDS:
                ns = None
            if ns is not None:
                destinations.add(ns)
            objects.append({'group': group, 'kind': kind, 'namespace': ns, 'doc': doc})
            per_child[name] += 1
        # A child that renders nothing (values the test did not give, a chart that ignores them) judges nothing: stop.
        if per_child[name] == 0:
            refuse(f'the child {name} renders no object')

    managed = sorted({o['doc']['metadata']['name'] for o in objects if o['kind'] == 'Namespace'
                      and (o['doc']['metadata'].get('labels') or {}).get('argocd.argoproj.io/managed-by') == argocd_ns})
    uncovered = set()
    for obj in objects:
        group, kind, ns = obj['group'], obj['kind'], obj['namespace']
        res = resource(kind)
        default = DEFAULT_WRITES.get(group, set())
        if '*' in default or res in default:
            continue
        if ns is None and (group, res) in cluster:
            continue
        if ns is not None and (ns == argocd_ns or ns in managed or (ns, group, res) in namespaced):
            continue
        uncovered.add(f"{group or 'core'}/{kind} {ns or '(cluster)'}")
    # The SCC as the chart renders it, to keep it equal to what the API server stores (cluster-opensearch 21.3.471: volumes
    # sorted, userNamespaceLevel set): a difference makes the Application OutOfSync for ever.
    scc = {o['doc']['metadata']['name']: {'volumes_sorted': o['doc'].get('volumes') == sorted(o['doc'].get('volumes') or []),
                                          'userNamespaceLevel': o['doc'].get('userNamespaceLevel')}
           for o in objects if o['kind'] == 'SecurityContextConstraints'}
    print(json.dumps({'objects': len(objects), 'per_child': per_child, 'managed_by': managed, 'uncovered': sorted(uncovered),
                      'scc': scc, 'destinations': sorted(destinations)}))


if __name__ == '__main__':
    main(*sys.argv[1:4])
