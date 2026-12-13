#!/usr/bin/env python3
# Read-only check: no Argo CD Application may carry a secret-like value in its Helm parameters, values, valuesObject,
# fileParameters, plugin env or jsonnet variables. Reads `oc get applications.argoproj.io -A -o json` on stdin.
# Prints NAMES ONLY (namespace/application: where path), never a value. Exit 0 clean, 1 finding, 2 cannot run (fail closed).
# Run with python3 -I.
import json, re, sys
try:
    import yaml
except Exception:
    print("cannot run: PyYAML missing", file=sys.stderr); sys.exit(2)

SECRETISH = re.compile(r'(pass(word|wd)?|token|secret|credentials?|creds?|api[-_]?key|private[-_]?key|access[-_]?key|'
                       r'secret[-_]?key|auth[-_]?key|bearer|client[-_]?secret)', re.I)
# Keys whose value is the NAME of a Secret, accepted only when the value is a DNS-1123 name (checked in memory, never printed).
NAME_ONLY = re.compile(r'^(existingSecret|[A-Za-z0-9]*[Ss]ecret[Nn]ame|[A-Za-z0-9]*[Ss]ecretRef|name|key)$')
NAME_PARENT = re.compile(r'([Ss]ecretRef|[Ss]ecretKeyRef|[Ss]ecret)$')
DNS = re.compile(r'^[a-z0-9]([-a-z0-9.]{0,251}[a-z0-9])?$')

def name_only(path, value):
    last = path[-1]
    parent = path[-2] if len(path) > 1 else ''
    if not isinstance(value, str) or not DNS.match(value):
        return False
    if last in ('name', 'key'):
        return bool(NAME_PARENT.search(parent))
    return bool(NAME_ONLY.match(last))

def walk(obj, path):
    if isinstance(obj, dict):
        for k, v in obj.items():
            yield from walk(v, path + [str(k)])
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            yield from walk(v, path + [str(i)])
    else:
        yield path, obj

def check_path(where, path, value, out):
    if any(SECRETISH.search(p) for p in path) and not name_only(path, value):
        out.append('%s %s' % (where, '.'.join(path)))

def main():
    try:
        doc = json.load(sys.stdin)
    except Exception:
        print("cannot run: input is not JSON", file=sys.stderr); return 2
    found = 0
    for app in doc.get('items', []):
        md = app.get('metadata', {}); spec = app.get('spec', {})
        sources = ([spec['source']] if spec.get('source') else []) + list(spec.get('sources') or [])
        out = []
        for src in sources:
            h = src.get('helm') or {}
            for p in h.get('parameters') or []:
                check_path('parameter', str(p.get('name', '')).split('.'), p.get('value'), out)
            for p in h.get('fileParameters') or []:
                check_path('fileParameter', str(p.get('name', '')).split('.'), None, out)
            if h.get('values'):
                try:
                    v = yaml.safe_load(h['values'])
                except Exception:
                    out.append('values (cannot be read: checked by hand)'); v = None
                for path, val in walk(v, []):
                    check_path('values', path, val, out)
            for path, val in walk(h.get('valuesObject') or {}, []):
                check_path('valuesObject', path, val, out)
            for e in ((src.get('plugin') or {}).get('env') or []):
                check_path('plugin env', [str(e.get('name', ''))], e.get('value'), out)
            j = ((src.get('directory') or {}).get('jsonnet') or {})
            for kind in ('extVars', 'tlas'):
                for e in j.get(kind) or []:
                    check_path('jsonnet ' + kind, [str(e.get('name', ''))], e.get('value'), out)
        if out:
            found += 1
            print('%s/%s: %s' % (md.get('namespace', '?'), md.get('name', '?'), ', '.join(sorted(set(out)))))
    return 1 if found else 0

sys.exit(main())
