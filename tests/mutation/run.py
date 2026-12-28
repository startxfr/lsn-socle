"""Mutation harness of the run path and of the gitops role (lsn-security rounds 7 to 10).

For each mutant, a copy of the tree gets one protection removed or widened (tests/mutation/mutants.py), the tests run on that copy in the execution
environment, and the mutant is
  KILLED    a test task failed (a `fatal: ... FAILED!` line and a recap with failed >= 1), on tests that pass on the unmutated tree: the protection is held by
            a test; the failing task is printed;
  SURVIVED  every test passed: add a case, or say why the protection needs none;
  UNKNOWN   no recap, or a failure that is not a test task (time out, the navigator did not start): rerun it, it counts for nothing;
  SKIP      the old text is no longer in the file as many times as expected: the mutant is out of date, update it;
  ERROR     the harness itself failed on this mutant.
Before any mutant, each suite it needs runs once on an unmutated copy (the BASELINE) and must end with failed=0: otherwise nothing is judged (exit 2).
In the make group, make run-image must work on the copy before test-make runs (a broken Makefile proves nothing: UNKNOWN), except when the last check of
the environment is what stops it: that is the protection failing closed, and the mutant is KILLED.
Exit 0 only when at least one mutant ran and every one is KILLED; 1 when one is not; 2 when the baseline fails, no mutant matches, or the harness fails.
It runs offline, calls no cloud API and touches the tree only through the copies (in $TMPDIR, removed at the end). The image must be built (make ee-build).
The make suite runs test-make in a new user and network namespace (unshare --map-current-user --net: the same uid, no network but a loopback that is
down), checked before the first mutant; without such a namespace the make suite does not run (exit 2). It cuts the network only: the Unix sockets
reached by a path (the D-Bus of the user, the podman pause process through $XDG_RUNTIME_DIR) and the files of the host stay reachable, and without a
mount namespace the stubs of test-make cannot stand in place of /usr/bin/podman, skopeo, aws or ansible-navigator. So MT8 and MT10, whose mutation
sends the tests to those real tools, are not run (lsn-main, 2026-12-25: leave them out by name); a design where the real tools cannot be reached is in
the backlog of v0.12.

  python3 tests/mutation/run.py --list
  python3 tests/mutation/run.py MK18 MP3              (names, or the first word of a name)
  python3 tests/mutation/run.py --jobs 1 --group precheck
  python3 tests/mutation/run.py --wide MK18           (skip the narrow tags, run the whole driver)

A mutant of the run path runs first on the tags of its file (TAGS in mutants.py: minutes), and on the whole driver only if it survives (about 20 minutes);
a mutant of the role gitops runs on tests/gitops/test.yml (about two hours), or on tests/gitops/suite.yml (suite gsuite: the root of chart suite,
minutes), one of the role tofu on tests/tofu/test.yml (minutes).
On a shared machine, run it niced, one job at a time (--jobs 1, the default).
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
GSUITE = 'tests/gitops/suite.yml'
TOFU = 'tests/tofu/test.yml'
MAKE = 'tests/make/test-make.sh'
RECAP = re.compile(r'^localhost\s+: ok=(\d+)\s+changed=\d+\s+unreachable=\d+\s+failed=(\d+)', re.M)
FATAL = re.compile(r'^fatal: \[localhost\]: FAILED!', re.M)
TASK = re.compile(r'^TASK \[(.*?)\] \*', re.M)
NO_NET = ['unshare', '--map-current-user', '--net', '--']


def no_network():
    """True when NO_NET gives a namespace whose only interface is the loopback (read from /proc/self/net/dev inside it)."""
    done = subprocess.run(NO_NET + ['cat', '/proc/self/net/dev'], capture_output=True, text=True, check=False)
    names = [line.split(':', 1)[0].strip() for line in done.stdout.splitlines()[2:] if ':' in line]
    return done.returncode == 0 and names == ['lo']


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
    """(failed count or None, the first failing test task or '', ok count or None)."""
    if playbook == MAKE:  # on the host: the image has no make
        # a mutant that breaks the Makefile itself proves nothing about the gate: no recap
        # except when what stops it is the last check of the environment (round 12): then the mutant left a variable of the environment recursive and the
        # check that fails closed caught it, which is the protection at work
        pre = subprocess.run(NO_NET + ['make', '-s', '--no-print-directory', 'run-image'], capture_output=True, text=True, cwd=dst, check=False,
                             env={'PATH': os.environ.get('PATH', '/usr/bin:/bin'), 'HOME': dst})
        if pre.returncode != 0:
            if re.search(r'^Makefile:\d+: \*\*\* [A-Za-z0-9_]+ of the environment was not made plain\.  Stop\.$', pre.stderr, re.M):
                return 1, 'the last check of the environment stopped make (make run-image)', 0
            return None, '', None
        done = subprocess.run(NO_NET + ['timeout', str(limit), 'sh', MAKE], capture_output=True, text=True, cwd=dst, check=False)
        fails = [line for line in done.stdout.splitlines() if line.startswith('FAIL ')]
        cases = re.search(r'^test-make: (\d+) cases, (\d+) failed$', done.stdout, re.M)
        if not cases or done.returncode not in (0, 1):
            return None, '', None
        return int(cases.group(2)), (fails[0][5:] if fails else ''), int(cases.group(1)) - int(cases.group(2))
    command = ['timeout', str(limit), 'ansible-navigator', 'run', playbook, '--eei', IMAGE, '--lf', log,
               '--eev', f'{dst}:/usr/share/ansible/collections/ansible_collections/startx/lasuite_socle:ro']
    if tags:
        command += ['--tags', tags]
    done = subprocess.run(command, capture_output=True, text=True, cwd=dst, check=False)
    out = re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', done.stdout)
    recaps = list(RECAP.finditer(out))
    if not recaps:
        return None, '', None
    found = recaps[-1]
    # the failure that ended the play is the last fatal line before the recap (a rescued one comes earlier and the play goes on)
    fatals = list(FATAL.finditer(out[:found.start()]))
    task = ''
    if fatals:
        before = TASK.findall(out[:fatals[-1].start()])
        task = before[-1] if before else ''
    return int(found.group(2)), task, int(found.group(1))


class Baselines:
    """Each (playbook, tags) runs once on an unmutated copy; a mutant is judged only against a baseline that passed."""

    def __init__(self, workdir, limit):
        self.workdir, self.limit = workdir, limit
        self.lock = threading.Lock()
        self.done = {}

    def passed(self, playbook, tags):
        key = (playbook, tags)
        with self.lock:
            if key not in self.done:
                self.done[key] = threading.Event(), {}
                owner, index = True, len(self.done)
            else:
                owner, index = False, 0
            event, result = self.done[key]
        if owner:
            dst = os.path.join(self.workdir, f'baseline{index}')
            copy_repo(dst)
            failed, task, ok = play(dst, playbook, tags, os.path.join(self.workdir, f'baseline{index}.log'),
                                    max(self.limit, 6000) if playbook == FULL else self.limit)
            result['ok'] = failed == 0
            label = f'{playbook} --tags {tags}' if tags else playbook
            print(f'BASELINE {label}: ' + ('ok=%s failed=0' % ok if failed == 0 else f'NOT PASSING (failed={failed}, task: {task or "no recap"})'),
                  flush=True)
            shutil.rmtree(dst, ignore_errors=True)
            event.set()
        event.wait()
        return result['ok']


def verdict_of(dst, playbook, tags, log, limit, baselines):
    if not baselines.passed(playbook, tags):
        return 'UNKNOWN', 'the baseline of these tests does not pass'
    failed, task, ok = play(dst, playbook, tags, log, limit)
    if failed is None:
        return 'UNKNOWN', 'no recap'
    if failed == 0:
        return 'SURVIVED', f'ok={ok} failed=0'
    if not task:
        return 'UNKNOWN', f'failed={failed} without a failing test task'
    return 'KILLED', f'task: {task}'


def judge(dst, mutant, wide, workdir, slot, limit, baselines):
    _name, path, _old, _new, _count, suite = mutant
    log = os.path.join(workdir, f'navigator-{slot}.log')
    if suite == 'full':
        return verdict_of(dst, FULL, '', log, max(limit, 6000), baselines) + ('test.yml',)
    if suite == 'make':
        return verdict_of(dst, MAKE, '', log, limit, baselines) + ('test-make',)
    if suite == 'gsuite':  # the root of chart suite: the final wait, the verifier and the refusals that it added (2026-12-28)
        return verdict_of(dst, GSUITE, '', log, limit, baselines) + ('suite.yml',)
    if suite == 'tofu':  # the role tofu, offline (a root without provider): round 11, S5
        return verdict_of(dst, TOFU, '', log, limit, baselines) + ('test-tofu',)
    tags = mutants.TAGS.get(path, '') if suite == 'runpath' else 'precheck'
    if tags and not wide:
        verdict, detail = verdict_of(dst, DRIVER, tags, log, limit, baselines)
        if verdict != 'SURVIVED':
            return verdict, detail, tags
    verdict, detail = verdict_of(dst, DRIVER, '', log, limit, baselines)
    return verdict, detail, 'whole driver'


def worker(slot, jobs, lock, workdir, wide, results, limit, baselines):
    dst = os.path.join(workdir, f'tree{slot}')
    while True:
        try:
            mutant = jobs.get_nowait()
        except queue.Empty:
            return
        name, path, old, new, count, _suite = mutant
        try:
            copy_repo(dst)
            target = os.path.join(dst, path)
            with open(target, encoding='utf-8') as handle:
                text = handle.read()
            if isinstance(old, tuple) != isinstance(new, tuple) or (isinstance(old, tuple) and len(old) != len(new)):
                raise ValueError('the old and new texts of the mutant do not have the same shape')
            pairs = list(zip(old, new)) if isinstance(old, tuple) else [(old, new)]
            counts = [text.count(o) for o, _n in pairs]
            if any(c != count for c in counts):
                with lock:
                    print(f'SKIP     {name}: the old text occurs {counts} times, {count} expected: the mutant is out of date', flush=True)
                    results.append('SKIP')
                continue
            for o, n in pairs:
                text = text.replace(o, n)
            with open(target, 'w', encoding='utf-8') as handle:
                handle.write(text)
            verdict, detail, where = judge(dst, mutant, wide, workdir, slot, limit, baselines)
        except Exception as error:  # the harness failed: never a verdict
            verdict, detail, where = 'ERROR', type(error).__name__, '-'
        with lock:
            print(f'{verdict:<9}{name} ({detail}; {where})', flush=True)
            results.append(verdict)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('names', nargs='*', help='mutants to run: a name or its first word (default: all)')
    parser.add_argument('--list', action='store_true', help='list the mutants and exit')
    parser.add_argument('--jobs', type=int, default=1)
    parser.add_argument('--group', choices=['runpath', 'precheck', 'full', 'gsuite', 'make', 'tofu'], help='only the mutants of this suite')
    parser.add_argument('--timeout', type=int, default=3000, help='seconds allowed to one run of the driver (a busy machine needs more); '
                        'the full play always gets 6000 at least')
    parser.add_argument('--wide', action='store_true', help='run the whole driver at once, without the narrow tags')
    args = parser.parse_args()
    chosen = [m for m in mutants.MUTANTS
              if (not args.names or any(m[0] == n or m[0].startswith(n + ' ') for n in args.names)) and (not args.group or m[5] == args.group)]
    unknown = [n for n in args.names if not any(m[0] == n or m[0].startswith(n + ' ') for m in mutants.MUTANTS)]
    if unknown:
        print('no mutant named: ' + ', '.join(unknown), file=sys.stderr)
        return 2
    if args.list:
        for name, path, _o, _n, _c, suite in chosen:
            print(f'{suite:<9}{name}  [{path}]')
        return 0
    if not chosen:
        print('no mutant matches', file=sys.stderr)
        return 2
    if any(m[5] == 'make' for m in chosen) and not no_network():
        print('no network namespace (unshare --map-current-user --net): the make suite does not run', file=sys.stderr)
        return 2
    jobs = queue.Queue()
    for mutant in chosen:
        jobs.put(mutant)
    lock = threading.Lock()
    results = []
    with tempfile.TemporaryDirectory(prefix='lsn-socle-mutation-') as workdir:
        baselines = Baselines(workdir, args.timeout)
        threads = [threading.Thread(target=worker, args=(i, jobs, lock, workdir, args.wide, results, args.timeout, baselines))
                   for i in range(max(1, args.jobs))]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()
        baseline_failed = any(not result.get('ok') for _event, result in baselines.done.values())
    print('summary: ' + ', '.join(f'{results.count(v)} {v}' for v in ('KILLED', 'SURVIVED', 'UNKNOWN', 'SKIP', 'ERROR')), flush=True)
    if not results or len(results) != len(chosen) or 'ERROR' in results or baseline_failed:
        return 2
    return 0 if results.count('KILLED') == len(results) else 1


if __name__ == '__main__':
    sys.exit(main())
