#!/usr/bin/env python3
# Read-only check (pipe `oc get ... -o json` into it, never to a terminal: that JSON holds the values): no Argo CD Application may carry a secret-like value in its Helm parameters, values, valuesObject,
# fileParameters, plugin env or jsonnet variables. Reads `oc get applications.argoproj.io -A -o json` on stdin.
# v7. Prints NAMES ONLY (namespace/application: where path), never a value. Exit 0 clean, 1 finding, 2 cannot run (fail closed).
# Run with python3 -I on a host; in an execution environment whose packages live in the user site, python -E -P.
import json, re, sys
try:
    import yaml
except Exception:
    print("cannot run: PyYAML missing", file=sys.stderr); sys.exit(2)

SECRETISH = re.compile(r'(pass(word|wd)?|pwd|(^|[^a-z])pw($|[^a-z])|token|secret|credentials?|creds?|api[-_]?key|private[-_]?key|access[-_]?key|'
                       r'secret[-_]?key|auth[-_]?key|bearer|client[-_]?secret|basic[-_]?auth|htpasswd)', re.I)
# Keys whose value is the NAME of a Secret, accepted only when the value is a DNS-1123 name (checked in memory, never printed).
NAME_ONLY = re.compile(r'^(existingSecret|[A-Za-z0-9]*[Ss]ecret[Nn]ame|[A-Za-z0-9]*[Ss]ecretRef)$')
NAME_PARENT = re.compile(r'([Ss]ecretRef|[Ss]ecretKeyRef|[Ss]ecret)$')
KEY_PARENT = re.compile(r'([Ss]ecretRef|[Ss]ecretKeyRef)$')     # a data key is a name only under a reference
HEX = re.compile(r'^[0-9a-fA-F]{20,}$')
SAFE_SEGMENT = re.compile(r'^[A-Za-z][A-Za-z0-9_-]{0,62}$|^[0-9]{1,6}$')
DNS = re.compile(r'^[a-z0-9]([-a-z0-9.]{0,251}[a-z0-9])?$')
DATA_KEY = re.compile(r'^[-._a-zA-Z0-9]{1,253}$')   # a key of a Secret (AWS_SECRET_ACCESS_KEY, tls.key): a name, not a value
USERINFO = re.compile(r'://[^/@\s]*@')
# The shape of a credential, wherever it sits (an AWS key id under storage.ident is not under a secret-like name): AWS key ids,
# GitHub tokens, a PEM private key.
KEY_SHAPE = re.compile(r'(^|[^A-Z0-9])(AKIA|ASIA|ABIA|ACCA|A3T[A-Z0-9])[A-Z0-9]{16}($|[^A-Z0-9])|-----BEGIN [A-Z ]*PRIVATE KEY|(^|[^A-Za-z0-9_])(gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})')

def looks_random(value):
    # A name is words joined by dashes or dots; a long run of hex, or letters and digits mixed with no separator, is a token.
    if HEX.match(value):
        return True
    return len(value) >= 16 and not re.search(r'[-._]', value) and re.search(r'[0-9]', value) and re.search(r'[A-Za-z]', value)

def key_like(seg):
    # A map key or a parameter name can itself be a credential (users: {<key id>: ...}): never printed, and a finding.
    return bool(KEY_SHAPE.search(seg)) or bool(looks_random(seg))

def shown(path):
    # The path is printed only up to the first secret-like segment, and a segment that is not a plain word is never printed:
    # a map key can itself be a credential (htpasswd: {"alice:<hash>": ...}).
    out = []
    for seg in path:
        out.append(seg if SAFE_SEGMENT.match(seg) and not key_like(seg) else '<key>')
        if SECRETISH.search(seg):
            if len(out) < len(path):
                out.append('*')
            break
    return '.'.join(out)

def name_only(path, value):
    last = path[-1]
    parent = path[-2] if len(path) > 1 else ''
    if value is None or isinstance(value, bool):
        return True  # a switch (password.enabled: true) holds no secret; a number may, and is judged below
    if isinstance(value, str) and re.search(r'(_?FILE|_?PATH|[Ff]ile|[Pp]ath)$', last) and re.fullmatch(r'/[A-Za-z0-9._/-]{1,252}', value):
        return True  # DB_PASSWORD_FILE: /run/secrets/db is where the secret is mounted, not the secret
    if not isinstance(value, str) or looks_random(value):
        return False
    if last == 'key' and KEY_PARENT.search(parent):
        return bool(DATA_KEY.match(value))
    if not DNS.match(value):
        return False
    if last == 'name':
        return bool(NAME_PARENT.search(parent))
    return bool(NAME_ONLY.match(last))

MAX_NODES = 200000

class TooLarge(Exception):
    pass

def walk(obj, path, count=None):
    # Bounded: YAML aliases can make a small document a huge tree.
    count = count if count is not None else [0]
    count[0] += 1
    if count[0] > MAX_NODES:
        raise TooLarge()
    if isinstance(obj, dict) and obj:
        # A name/value pair (env: [{name: DB_PASSWORD, value: ...}], extraEnv, plugin env): the value is judged under its name.
        pair = isinstance(obj.get('name'), str) and 'value' in obj
        for k, v in obj.items():
            if pair and k == 'value':
                yield from walk(v, path + [obj['name']], count)
            else:
                yield from walk(v, path + [str(k)], count)
    elif isinstance(obj, list) and obj:
        for i, v in enumerate(obj):
            yield from walk(v, path + [str(i)], count)
    else:
        yield path, obj

def check_path(where, path, value, out):
    if any(key_like(seg) for seg in path):
        out.append('%s %s (a name with the shape of a key id, token or random secret)' % (where, shown(path) or '<value>'))
        return
    if isinstance(value, (dict, list)):
        return  # an empty map or list: only its name is judged (secret: {} is a common placeholder)
    if isinstance(value, str) and USERINFO.search(value):
        out.append('%s %s (a URL with a user name or a password)' % (where, shown(path) or '<value>'))
        return
    if isinstance(value, str) and KEY_SHAPE.search(value):
        out.append('%s %s (a value with the shape of a key id, token or private key)' % (where, shown(path) or '<value>'))
        return
    if any(SECRETISH.search(p) for p in path) and not name_only(path, value):
        out.append('%s %s' % (where, shown(path)))

def main():
    try:
        doc = json.load(sys.stdin)
    except Exception:
        print("cannot run: input is not JSON", file=sys.stderr); return 2
    found = 0
    for app in doc.get('items', []):
        try:
            found += check_app(app)
        except Exception as e:
            found += 1
            md = app.get('metadata', {}) if isinstance(app, dict) else {}
            why = 'too large' if isinstance(e, TooLarge) else 'cannot be read'
            print('%s/%s: %s (checked by hand)' % (md.get('namespace', '?'), md.get('name', '?'), why))
    return 1 if found else 0

def check_app(app):
    found = 0
    if True:
        md = app.get('metadata', {}); spec = app.get('spec', {})
        sources = ([spec['source']] if spec.get('source') else []) + list(spec.get('sources') or [])
        out = []
        for src in sources:
            if USERINFO.search(str(src.get('repoURL', ''))):
                out.append('repoURL holds a user name or a password')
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
            k = src.get('kustomize') or {}
            for path, val in walk(k, []):
                check_path('kustomize', path, val, out)
            j = ((src.get('directory') or {}).get('jsonnet') or {})
            for kind in ('extVars', 'tlas'):
                for e in j.get(kind) or []:
                    check_path('jsonnet ' + kind, [str(e.get('name', ''))], e.get('value'), out)
        if out:
            found += 1
            print('%s/%s: %s' % (md.get('namespace', '?'), md.get('name', '?'), ', '.join(sorted(set(out)))))
    return found

try:
    rc = main()
except Exception:
    print("cannot run: unexpected input", file=sys.stderr)
    rc = 2
sys.exit(rc)
