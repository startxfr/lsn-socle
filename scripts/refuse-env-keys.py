#!/usr/bin/env python3
"""Refuse an environment file, or the EXTRA of make run, that sets what no role reads from outside, or that holds a template.

make run loads the file with -e @file and EXTRA with -e, and extra variables beat every fact a role sets (lsn-security, round 4 MF2, round 5 MF7,
MF8 and S1). So:
  - a key is accepted only if it is socle_* or one of the options below, which the documentation gives for the roles tofu and openshift_install
    (a name that a role sets itself, such as openshift_install_on_path or openshift_install_sha256, is refused: it would skip a verification);
  - no string of the file, key or value, at any depth, may hold a Jinja template ({{, {% or {#): Ansible renders extra variables lazily, so a
    template can give a name or a path that changes between the check and the write, or run a command on the controller (lookup('pipe', ...)).
It prints key NAMES only, never a value. Exit 0 accepted, 1 refused, 2 cannot run (fail closed). A YAML file with several documents, with a tag such
as !vault, or that cannot be read gives 2.

usage: refuse-env-keys.py <environment file>
       refuse-env-keys.py --extra "<the EXTRA string of make run>"   (only -e, --extra-vars, --check, --diff, -C and -D are accepted)
       refuse-env-keys.py --extra-env                              (the same, with the EXTRA that make exports)
"""
import json
import os
import re
import shlex
import sys

# Documented options of the roles tofu and openshift_install (docs/environment-file.md, "Role options"), and the ones that make run itself gives.
# Not the ones that choose a binary, a mirror, a key fingerprint or extra arguments of a tool: they are set in the playbook or the role, not here.
OPTIONS = frozenset({
    'tofu_action', 'tofu_destroy', 'tofu_apply_sha256', 'tofu_variables', 'tofu_tags', 'tofu_backend', 'tofu_state_key', 'tofu_min_version',
    'tofu_unlock_id', 'tofu_unlock_confirm', 'openshift_install_confirm_destroy',
})
SOCLE = re.compile(r'socle_[a-z0-9_]+')
TEMPLATE = re.compile(r'\{\{|\{%|\{#')
FLAGS = frozenset({'--check', '-C', '--diff', '-D'})


class Refused(Exception):
    pass


def allowed_key(key):
    return isinstance(key, str) and (SOCLE.fullmatch(key) is not None or key in OPTIONS)


def walk(value, path='', depth=0):
    """Every string of the value, key or value, is free of a template; names only in the messages."""
    if depth > 20:
        raise Refused('the file is nested too deep')
    if isinstance(value, str):
        if TEMPLATE.search(value):
            raise Refused(f'a template (Jinja) in {path or "a value"}: extra variables are rendered lazily, so it could change after the checks')
    elif isinstance(value, dict):
        for key, item in value.items():
            if isinstance(key, str) and TEMPLATE.search(key):
                raise Refused(f'a template (Jinja) in a key under {path or "the top level"}')
            walk(item, f'{path}.{str(key)[:40]}' if path else str(key)[:40], depth + 1)
    elif isinstance(value, list):
        for index, item in enumerate(value):
            walk(item, f'{path}[{index}]', depth + 1)


def check_mapping(data):
    if not isinstance(data, dict):
        raise Refused('it is not a mapping of keys')
    bad = sorted(str(key) for key in data if not allowed_key(key))
    if bad:
        raise Refused('keys that no role reads from an environment file (only socle_* and the documented tofu and openshift_install options): '
                      + ', '.join(name[:40] for name in bad[:20]))
    walk(data)


def load_file(path):
    try:
        import yaml
    except ImportError as error:
        raise SystemExit(fail('cannot run: PyYAML is missing')) from error
    try:
        with open(path, encoding='utf-8') as handle:
            data = yaml.safe_load(handle)
    except (OSError, yaml.YAMLError, UnicodeDecodeError):
        raise SystemExit(fail('cannot run: the file cannot be read as one YAML document without tags'))
    return {} if data is None else data


def fail(message, code=2):
    print(message, file=sys.stderr)
    return code


def check_extra(extra):
    try:
        tokens = shlex.split(extra)
    except ValueError:
        raise Refused('EXTRA is not a string that a shell can split')
    index = 0
    while index < len(tokens):
        token = tokens[index]
        if token in FLAGS:
            index += 1
            continue
        if token in ('-e', '--extra-vars') and index + 1 < len(tokens):
            value = tokens[index + 1]
            index += 2
        elif token.startswith('--extra-vars='):
            value = token.split('=', 1)[1]
            index += 1
        else:
            raise Refused('EXTRA accepts -e, --extra-vars, --check, --diff, -C and -D only')
        if value.startswith('@'):
            check_mapping(load_file(value[1:]))
        elif value.lstrip().startswith('{'):
            try:
                check_mapping(json.loads(value))
            except ValueError:
                raise SystemExit(fail('cannot run: an -e value starts with { and is not JSON'))
        else:
            pairs = shlex.split(value)
            if not pairs or any('=' not in pair for pair in pairs):
                raise Refused('an -e value is neither @file, JSON nor key=value')
            check_mapping({pair.split('=', 1)[0]: pair.split('=', 1)[1] for pair in pairs})


def main(argv):
    try:
        if len(argv) == 3 and argv[1] == '--extra':
            check_extra(argv[2])
        elif len(argv) == 2 and argv[1] == '--extra-env':
            check_extra(os.environ.get('EXTRA', ''))
        elif len(argv) == 2 and not argv[1].startswith('-'):
            check_mapping(load_file(argv[1]))
        else:
            return fail('usage: refuse-env-keys.py <environment file> | --extra "<EXTRA>"')
    except Refused as error:
        return fail(f'refused: {error}', 1)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
