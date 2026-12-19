#!/usr/bin/env python3
"""Mutation harness of the run path and of the gitops role (lsn-security rounds 7 to 9).

For each mutant, a copy of the tree gets one protection removed or widened (tests/mutation/mutants.py), the tests run on that copy in the execution
environment, and the mutant is
  KILLED    a test failed: the protection is held by a test;
  SURVIVED  every test passed: add a case, or say why the protection needs none;
  UNKNOWN   no result (time out, no recap): rerun it with the machine idle, it counts for nothing.
It runs offline, calls no cloud API and touches the tree only through the copies (in $TMPDIR, removed at the end). The image must be built (make ee-build).

  python3 tests/mutation/run.py --list
  python3 tests/mutation/run.py MK18 MP3              (names, or the first word of a name)
  python3 tests/mutation/run.py --jobs 2 --group precheck
  python3 tests/mutation/run.py --wide MK18           (skip the narrow tags, run the whole driver)

A mutant of the run path runs first on the tags of its file (TAGS in mutants.py: minutes), and on the whole driver only if it survives (about 20 minutes);
a mutant of the role runs on tests/gitops/test.yml (about two hours). Three jobs by default: more only make the machine slower and give UNKNOWN.
"""
import argparse
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
import threading

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import mutants  # noqa: E402

IMAGE = os.environ.get('LSN_SOCLE_EE_IMAGE', 'localhost/lsn-socle-ee:dev')
DRIVER = 'tests/gitops/run-path-driver.yml'
FULL = 'tests/gitops/test.yml'
RECAP = re.compile(r'localhost\s+: ok=(\d+)\s+changed=\d+\s+unreachable=\d+\s+failed=(\d+)')


def copy_repo(dst):
    shutil.rmtree(dst, ignore_errors=True)
    files = subprocess.run(['git', 'ls-files', '-co', '--exclude-standard', '-z'], cwd=REPO, capture_output=True, check=True).stdout.split(b'\0')
    for name in files:
        if not name:
            continue
        name = name.decode()
        src = os.path.join(REPO, name)
        if not os.path.isfile(src):
            continue
        target = os.path.join(dst, name)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy2(src, target)
    subprocess.run(['git', 'init', '-q', '.'], cwd=dst, check=True)


def play(dst, playbook, tags, log, limit):
    command = ['timeout', str(limit), 'ansible-navigator', 'run', playbook, '--eei', IMAGE, '--lf', log,
               '--eev', f'{dst}:/usr/share/ansible/collections/ansible_collections/startx/lasuite_socle:ro']
    if tags:
        command += ['--tags', tags]
    done = subprocess.run(command, capture_output=True, text=True, cwd=dst, check=False)
    out = re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', done.stdout)
    found = RECAP.search(out)
    if not found:
        return 'UNKNOWN', 'no recap'
    return ('KILLED' if found.group(2) != '0' else 'SURVIVED'), f'ok={found.group(1)} failed={found.group(2)}'


def judge(dst, mutant, wide, workdir, slot, limit):
    name, path, _old, _new, _count, suite = mutant
    log = os.path.join(workdir, f'navigator-{slot}.log')
    if suite == 'full':
        return play(dst, FULL, '', log, max(limit, 6000)) + ('test.yml',)
    tags = mutants.TAGS.get(path, '') if suite == 'runpath' else 'precheck'
    if tags and not wide:
        verdict, detail = play(dst, DRIVER, tags, log, limit)
        if verdict != 'SURVIVED':
            return verdict, detail, tags
    verdict, detail = play(dst, DRIVER, '', log, limit)
    return verdict, detail, 'whole driver'


def worker(slot, jobs, lock, workdir, wide, results, limit):
    dst = os.path.join(workdir, f'tree{slot}')
    while True:
        try:
            mutant = jobs.get_nowait()
        except queue.Empty:
            return
        name, path, old, new, count, _suite = mutant
        copy_repo(dst)
        target = os.path.join(dst, path)
        with open(target, encoding='utf-8') as handle:
            text = handle.read()
        if text.count(old) != count:
            with lock:
                print(f'SKIP     {name}: the old text occurs {text.count(old)} times, {count} expected: the mutant is out of date', flush=True)
                results.append('SKIP')
            continue
        with open(target, 'w', encoding='utf-8') as handle:
            handle.write(text.replace(old, new))
        verdict, detail, where = judge(dst, mutant, wide, workdir, slot, limit)
        with lock:
            print(f'{verdict:<9}{name} ({detail}; {where})', flush=True)
            results.append(verdict)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('names', nargs='*', help='mutants to run: a name or its first word (default: all)')
    parser.add_argument('--list', action='store_true', help='list the mutants and exit')
    parser.add_argument('--jobs', type=int, default=3)
    parser.add_argument('--group', choices=['runpath', 'precheck', 'full'], help='only the mutants of this suite')
    parser.add_argument('--timeout', type=int, default=3000, help='seconds allowed to one run of the driver (a busy machine needs more); the full play always gets 6000 at least')
    parser.add_argument('--wide', action='store_true', help='run the whole driver at once, without the narrow tags')
    args = parser.parse_args()
    chosen = [m for m in mutants.MUTANTS
              if (not args.names or any(m[0] == n or m[0].startswith(n + ' ') for n in args.names)) and (not args.group or m[5] == args.group)]
    if args.list:
        for name, path, _o, _n, _c, suite in chosen:
            print(f'{suite:<9}{name}  [{path}]')
        return 0
    if not chosen:
        print('no mutant matches', file=sys.stderr)
        return 2
    jobs = queue.Queue()
    for mutant in chosen:
        jobs.put(mutant)
    lock = threading.Lock()
    results = []
    with tempfile.TemporaryDirectory(prefix='lsn-socle-mutation-') as workdir:
        threads = [threading.Thread(target=worker, args=(i, jobs, lock, workdir, args.wide, results, args.timeout)) for i in range(max(1, args.jobs))]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
    print('summary: ' + ', '.join(f'{results.count(v)} {v}' for v in ('KILLED', 'SURVIVED', 'UNKNOWN', 'SKIP')), flush=True)
    return 0 if results.count('KILLED') == len(results) else 1


if __name__ == '__main__':
    sys.exit(main())
