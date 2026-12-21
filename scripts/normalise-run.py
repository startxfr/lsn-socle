"""Turn what a person gives to `make run` into the ONE file of extra variables that Ansible gets, after checking it.

Why (lsn-security, rounds 4 to 6, MF2, MF7, MF8, MF12, MF14, S1): extra variables beat every fact a role sets, and Ansible renders their strings as templates
(a lookup('pipe', ...) runs a command on the controller). Filtering the syntax of the YAML file and of EXTRA cannot win: Ansible's YAML loader and its
key=value parser read more than a checker does (tags such as !!omap, a #jinja2: header, \\x and octal escapes, `\\ ` in a key). So Ansible never sees the
text of the person. It sees strict JSON written here, from data that this script parsed and judged:

  environment file   yaml.safe_load without aliases, tags or implicit timestamps; keys socle_* only (not the ones set below); scalar types str, int,
                     float, bool, null; no template syntax, no #jinja2, no control, format, private-use or unassigned character in any string or key, no
                     key starting with __ansible; depth, size and number of nodes bounded.
  STEP, SHA, KUBECONFIG_FILE, EXTRA   from the environment (make exports them as RUN_*, raw), never from a command line: STEP ^[a-z0-9-]{1,40}$, SHA
                     empty or 64 hex digits, KUBECONFIG_FILE a plain path to an existing file (the real path is used); EXTRA only `--check`, `--diff`
                     and `-e KEY=VALUE` with KEY socle_* or one of three confirmations, VALUE from a
                     strict character class, no repeated key.
It prints the validated flags, one per line, and nothing else on stdout; messages go to stderr and never hold a value. Exit 0 accepted, 1 refused, 2 cannot run.

usage: normalise-run.py --out <json file>      (reads RUN_ENV, RUN_STEP, RUN_SHA, RUN_KUBECONFIG_FILE, RUN_EXTRA and HOME from the environment)
       normalise-run.py --check-file <yaml>    (judges one file only, for the tests)
"""
import os
import sys

# Python puts the directory of the script first in sys.path: a yaml.py, json.py or re.py planted next to this file would be imported in place of the real module
# (lsn-security, round 7, the import-planting vector). `python -P` does the same on 3.11 and later; this works on every version, and it runs before any module
# that is not already loaded at start-up (os and sys are). Every entry that is the current directory ('') or the directory of this file, by its real path, goes.
_HERE = os.path.realpath(os.path.dirname(os.path.abspath(__file__)))
sys.path[:] = [entry for entry in sys.path if entry != '' and os.path.realpath(entry) != _HERE]

import json  # noqa: E402
import math  # noqa: E402
import re  # noqa: E402
import unicodedata  # noqa: E402

MAX_BYTES = 1 << 20
MAX_NODES = 5000
MAX_DEPTH = 20
MAX_INT = 1 << 53
SET_HERE = frozenset({'socle_step', 'socle_kubeconfig', 'tofu_apply_sha256'})
CONFIRMATIONS = frozenset({'tofu_unlock_id', 'tofu_unlock_confirm', 'openshift_install_confirm_destroy'})
SOCLE = re.compile(r'socle_[a-z0-9_]+')
STEP = re.compile(r'[a-z0-9-]{1,40}')
SHA = re.compile(r'[0-9a-f]{64}')
PATH = re.compile(r'[A-Za-z0-9._/~-]{1,300}')
VALUE = re.compile(r'[A-Za-z0-9._/:@,~-]{1,200}')
TEMPLATE = re.compile(r'\{\{|\{%|\{#|#jinja2', re.IGNORECASE)
BAD_CATEGORIES = frozenset({'Cc', 'Cf', 'Co', 'Cs', 'Cn', 'Zl', 'Zp'})
TAGS_OK = frozenset({'tag:yaml.org,2002:str', 'tag:yaml.org,2002:int', 'tag:yaml.org,2002:float', 'tag:yaml.org,2002:bool',
                     'tag:yaml.org,2002:null', 'tag:yaml.org,2002:map', 'tag:yaml.org,2002:seq'})


class Refused(Exception):
    pass


class CannotRun(Exception):
    pass


def check_string(text, where):
    if TEMPLATE.search(text):
        raise Refused(f'template syntax or a #jinja2 header in {where}: Ansible would render it')
    for char in text:
        if unicodedata.category(char) in BAD_CATEGORIES:
            raise Refused(f'a control, format, private-use, line-separator or unassigned character in {where}')


def line_of(node):
    return f'line {node.start_mark.line + 1}'


def judge_node(node, yaml, state, depth=0):
    """The YAML node tree, before any Python object is built: only plain tags, no alias, no anchor, no merge key, a bounded size.

    A message names a line, never a text."""
    state['nodes'] += 1
    if state['nodes'] > MAX_NODES:
        raise Refused(f'more than {MAX_NODES} nodes')
    if depth > MAX_DEPTH:
        raise Refused(f'nested deeper than {MAX_DEPTH} levels')
    where = line_of(node)
    if node.tag not in TAGS_OK:
        raise Refused(f'a YAML tag that is not a plain scalar, list or mapping, at {where}')
    if isinstance(node, yaml.MappingNode):
        names = [key.value for key, _node in node.value if isinstance(key, yaml.ScalarNode)]
        if len(names) != len(set(names)):
            raise Refused(f'a key given twice, in the mapping at {where}')
        for key, value in node.value:
            state['nodes'] += 1  # a key counts as a node
            if state['nodes'] > MAX_NODES:
                raise Refused(f'more than {MAX_NODES} nodes')
            if not isinstance(key, yaml.ScalarNode) or key.tag != 'tag:yaml.org,2002:str':
                raise Refused(f'a key that is not a string, at {line_of(key)}')
            check_string(key.value, f'a key at {line_of(key)}')
            if key.value.startswith('__ansible'):
                raise Refused(f'a key that starts with __ansible (Ansible reads it as a marker), at {line_of(key)}')
            if depth == 0 and not SOCLE.fullmatch(key.value):
                raise Refused(f'keys that are not socle_* (first at {line_of(key)}); '
                              'the roles read nothing else from the file, per-run values go to STEP, SHA and EXTRA')
            if depth == 0 and key.value in SET_HERE:
                raise Refused(f'a key that the checker sets itself (STEP, KUBECONFIG_FILE, SHA), at {line_of(key)}')
            judge_node(value, yaml, state, depth + 1)
    elif isinstance(node, yaml.SequenceNode):
        for item in node.value:
            judge_node(item, yaml, state, depth + 1)
    elif node.tag == 'tag:yaml.org,2002:str':
        check_string(node.value, where)


def judge_data(value, depth=0):
    """The Python objects: types, numbers and nothing else."""
    if isinstance(value, bool) or value is None:
        return
    if isinstance(value, int):
        if abs(value) > MAX_INT:
            raise Refused('an integer beyond 2^53')
    elif isinstance(value, float):
        if not math.isfinite(value) or abs(value) > MAX_INT:
            raise Refused('a float that is not finite or beyond 2^53')
    elif isinstance(value, str):
        pass
    elif isinstance(value, dict):
        for key, item in value.items():
            if not isinstance(key, str):
                raise Refused('a key that is not a string')
            judge_data(item, depth + 1)
    elif isinstance(value, list):
        for item in value:
            judge_data(item, depth + 1)
    else:
        raise Refused(f'a value of type {type(value).__name__}')


def load_file(path):
    try:
        import yaml
    except ImportError as error:
        raise CannotRun('PyYAML is missing') from error
    try:
        with open(path, 'rb') as handle:
            raw = handle.read(MAX_BYTES + 1)  # never more than the limit and one byte, whatever the file is (a device, a huge file)
        if len(raw) > MAX_BYTES:
            raise Refused('the file is larger than 1 MiB')
        text = raw.decode('utf-8')
    except (OSError, UnicodeDecodeError) as error:
        raise CannotRun('the environment file cannot be read as UTF-8') from error
    try:
        events = list(yaml.parse(text, Loader=yaml.SafeLoader))
        if sum(isinstance(event, yaml.DocumentStartEvent) for event in events) > 1:
            raise Refused('the file holds several YAML documents')
        if any(isinstance(event, yaml.AliasEvent) or getattr(event, 'anchor', None) for event in events):
            raise Refused('an anchor or an alias (a YAML alias can expand without bound)')

        class Plain(yaml.SafeLoader):
            """No implicit timestamp: a date stays a string."""

        Plain.yaml_implicit_resolvers = {key: [(tag, regexp) for tag, regexp in resolvers if tag != 'tag:yaml.org,2002:timestamp']
                                         for key, resolvers in yaml.SafeLoader.yaml_implicit_resolvers.items()}
        loader = Plain(text)
        try:
            node = loader.get_single_node()
            if node is None:
                return {}
            judge_node(node, yaml, {'nodes': 0})
            try:
                data = loader.construct_document(node)
            except RecursionError:
                raise
            except Exception as error:  # a tag on a scalar it cannot read (!!int x): the error text would hold the value
                raise Refused('a scalar that its YAML tag cannot read') from error
        finally:
            loader.dispose()
    except yaml.YAMLError as error:
        raise CannotRun('the file is not YAML that a loader without tags accepts') from error
    except RecursionError as error:
        raise Refused('nested too deep') from error
    judge_data(data)
    return data


def judge_environment(data):
    if not isinstance(data, dict):
        raise Refused('the environment file is not a mapping of keys')
    if any(not SOCLE.fullmatch(key) for key in data):
        raise Refused('keys that are not socle_* (the roles read nothing else from the file; per-run values go to STEP, SHA and EXTRA)')


def judge_extra(extra):
    """EXTRA: space-separated words, from a strict character class only."""
    if extra == '':
        return [], {}
    if not re.fullmatch(r'[A-Za-z0-9._/:@=,~ -]{1,2000}', extra) or '  ' in extra or extra != extra.strip():
        raise Refused('EXTRA holds a character that is not in [A-Za-z0-9._/:@=,~-], or two spaces in a row')
    words = extra.split(' ')
    flags, pairs, index = [], {}, 0
    while index < len(words):
        word = words[index]
        if word in ('--check', '--diff'):
            if word not in flags:
                flags.append(word)
            index += 1
        elif word == '-e' and index + 1 < len(words):
            pair = words[index + 1]
            if pair.count('=') != 1:
                raise Refused('-e takes KEY=VALUE with one =')
            key, value = pair.split('=')
            if not (SOCLE.fullmatch(key) or key in CONFIRMATIONS) or key in SET_HERE:
                raise Refused(f'-e takes socle_* or one of {", ".join(sorted(CONFIRMATIONS))}; '
                              'socle_step, socle_kubeconfig and the plan hash have their own argument')
            if not VALUE.fullmatch(value):
                raise Refused(f'-e {key}: the value is empty or has a character outside [A-Za-z0-9._/:@,~-]')
            if key in pairs:
                raise Refused(f'-e {key} is given twice')
            pairs[key] = value
            index += 2
        else:
            raise Refused('EXTRA accepts --check, --diff and -e KEY=VALUE only')
    return flags, pairs


def absolute(path, home):
    if not PATH.fullmatch(path) or '..' in path.split('/'):
        raise Refused('a path must be made of [A-Za-z0-9._/~-] and hold no .. segment')
    if path.startswith('~'):
        if not (path == '~' or path.startswith('~/')):
            raise Refused('only ~ and ~/... are expanded')
        path = home + path[1:]
    return os.path.abspath(path)


def run(out):
    env = os.environ
    home = env.get('HOME', '')
    if not home.startswith('/'):
        raise CannotRun('HOME is not set')
    data_path = absolute(env.get('RUN_ENV', ''), home) if env.get('RUN_ENV') else None
    if data_path is None:
        raise Refused('ENV is empty: no environment file')
    data = load_file(data_path)
    judge_environment(data)
    step = env.get('RUN_STEP', '')
    if not STEP.fullmatch(step):
        raise Refused('STEP must be ^[a-z0-9-]{1,40}$')
    sha = env.get('RUN_SHA', '')
    if sha and not SHA.fullmatch(sha):
        raise Refused('SHA must be 64 lower-case hex digits, or empty')
    flags, pairs = judge_extra(env.get('RUN_EXTRA', ''))
    merged = dict(data)
    merged['socle_step'] = step
    if sha:
        merged['tofu_apply_sha256'] = sha
    kubeconfig = env.get('RUN_KUBECONFIG_FILE', '')
    lines = [f'FLAG {flag}' for flag in flags]
    if kubeconfig:
        kube = os.path.realpath(absolute(kubeconfig, home))
        if not os.path.isfile(kube):  # a missing path or a directory (~ is the whole home) would be mounted into the container as it is
            raise Refused('the kubeconfig is not a file')
        # The typed path was checked, the path that a link resolves to was not: its name is someone else's text (an extracted archive, a shared folder). It goes
        # into the file of extra variables, which the roles render, and into a mount specification (lsn-security, round 8, MF-1).
        # The same rule as the typed one,
        # which also bans `:`, `,` and a line break, and the same check of any character.
        if not PATH.fullmatch(kube) or kube == '/' or '..' in kube.split('/'):
            raise Refused('the kubeconfig resolves to a path with a character that is not allowed: [A-Za-z0-9._/~-] only')
        check_string(kube, 'the real path of the kubeconfig')
        folder = os.stat(os.path.dirname(kube))
        if folder.st_uid != os.getuid() or folder.st_mode & 0o022:  # a file there could be replaced between this check and the mount
            raise Refused('the directory of the kubeconfig is not yours alone to write: owner, group or world write')
        merged['socle_kubeconfig'] = kube
        lines.append(f'KUBECONFIG {kube}')
    for key, value in pairs.items():
        merged[key] = value
    judge_data(merged)
    try:
        descriptor = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)  # never over a file that is already there
    except OSError as error:
        raise CannotRun('the file of extra variables cannot be created (it exists, or the directory is not writable)') from error
    with os.fdopen(descriptor, 'w', encoding='ascii') as handle:
        json.dump(merged, handle, ensure_ascii=True, allow_nan=False, sort_keys=True)
    return lines


def main(argv):
    try:
        if len(argv) == 3 and argv[1] == '--out':
            for line in run(argv[2]):
                print(line)
            return 0
        if len(argv) == 3 and argv[1] == '--check-file':
            judge_environment(load_file(argv[2]))
            return 0
        print('usage: normalise-run.py --out <json file> | --check-file <yaml>', file=sys.stderr)
        return 2
    except Refused as error:
        print(f'refused: {error}', file=sys.stderr)
        return 1
    except CannotRun as error:
        print(f'cannot run: {error}', file=sys.stderr)
        return 2
    except RecursionError:
        print('refused: nested too deep', file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
