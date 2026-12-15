#!/usr/bin/env python3
"""Refuse an environment file that carries a key outside the ones the roles read.

make run loads the file with -e @file, and extra variables beat every fact a role sets, so a key such as gitops_ns_squatted would make the
checks of a role pass (lsn-security, round 4, MF2). Only socle_* keys, and the documented options of the roles tofu and openshift_install
(tofu_*, openshift_install_*), are accepted. It prints key NAMES only, never a value. Exit 0 accepted, 1 refused, 2 cannot run (fail closed).
"""
import re
import sys

ALLOWED = re.compile(r'^(socle_[a-z0-9_]+|tofu_[a-z0-9_]+|openshift_install_[a-z0-9_]+)$')


def main(argv):
    if len(argv) != 2:
        print('usage: refuse-env-keys.py <environment file>', file=sys.stderr)
        return 2
    try:
        import yaml
    except ImportError:
        print('cannot run: PyYAML is missing', file=sys.stderr)
        return 2
    try:
        with open(argv[1], encoding='utf-8') as handle:
            data = yaml.safe_load(handle)
    except (OSError, yaml.YAMLError):
        print('cannot run: the environment file cannot be read as YAML', file=sys.stderr)
        return 2
    if data is None:
        data = {}
    if not isinstance(data, dict):
        print('refused: the environment file is not a mapping of keys', file=sys.stderr)
        return 1
    bad = sorted(str(key) for key in data if not isinstance(key, str) or not ALLOWED.match(key))
    if bad:
        # Names only, cut: a key can be a secret by mistake.
        print('refused: keys that no role reads from an environment file (only socle_*, tofu_* and openshift_install_* are accepted): '
              + ', '.join(name[:40] for name in bad[:20]), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
